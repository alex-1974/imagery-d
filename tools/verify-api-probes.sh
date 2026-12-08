#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
compiler="${DC:-dmd}"
probe_configuration="${API_PROBE_CONFIG:-default}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# DUB resolves the same actual dependency graph as an ordinary consumer.
dub describe --compiler="$compiler" --config="$probe_configuration" > "$tmp/describe.json"
mapfile -t include_paths < <(python3 - "$tmp/describe.json" <<'PY'
import json,pathlib,sys
d=json.loads(pathlib.Path(sys.argv[1]).read_text())
for package in d.get("packages", []):
    base=pathlib.Path(package["path"])
    for path in package.get("importPaths", []):
        print("-I="+str((base / path).resolve()))
PY
)
# Keep positive probes strict. DMD rejects every deprecation; LDC also emits
# unrelated mir-core LLVM_version deprecations, so reject its safety diagnostics
# explicitly without hiding other output. Negative probes remain compile-only.
strict_flags=()
configuration_flags=()
case "$(basename "$compiler")" in
    ldc*) ;;
    *) strict_flags=(-de) ;;
esac
case "$probe_configuration" in
    opencv) version=ImageryOpenCV ;;
    geometry) version=ImageryGeometry ;;
    *) version= ;;
esac
if [[ -n "$version" ]]; then
    case "$(basename "$compiler")" in
        ldc*) configuration_flags=(--d-version="$version") ;;
        *) configuration_flags=(-version="$version") ;;
    esac
fi

compile_positive() {
    local name="$1"
    shift
    local log="$tmp/${name}.log"
    if ! "$compiler" -c -preview=dip1000 "${strict_flags[@]}" "${configuration_flags[@]}" \
        "${include_paths[@]}" "$@" -of="$tmp/${name}.o" >"$log" 2>&1; then
        cat "$log" >&2
        return 1
    fi
    cat "$log"
    if grep -E 'Deprecation:.*@safe' "$log"; then
        echo "ERROR: positive API probe relies on deprecated unsafe calls: $name" >&2
        return 1
    fi
}
for check in borrow_positive worker32_positive queue_parameters_positive quality_weights_positive mosaic_positive components_positive region_program_positive display_positive planar_positive source_plane_positive copy_roi_positive owned_result_positive ufcs_positive ranges_positive raster_ops_positive matching_positive resize_positive convolution_positive threshold_positive transform_positive mask_topology_positive color_ops_positive contours_positive watershed_positive; do
    compile_positive "$check" "tests/api_contract/${check}.d"
done
case "$(basename "$compiler")" in
    ldc*) ;;
    *) compile_positive result_storage_canary tests/api_contract/result_storage_canary.d ;;
esac

for check in copy_roi_raw_disabled borrow_escape unsupported_double into_not_public destination_not_public worker32_mutable_result worker32_copy queue_clahe mosaic_borrow_escape mosaic_callback_escape component_label_escape region_graph_mutation display_callback_escape lazy_path_copy canny_copy source_plane_callback_escape source_plane_ref_escape ranges_samples_escape ranges_rows_escape ranges_tiles_escape ranges_container_escape ranges_lazy_spatial ufcs_status_chain raster_ops_borrow_escape matching_mutation matching_workspace_copy matching_unsupported matching_scope_escape resize_workspace_copy resize_plan_injection convolution_workspace_copy convolution_plan_injection convolution_unsharp_plan_injection convolution_unsupported convolution_borrow_escape threshold_workspace_copy threshold_unsupported threshold_borrow_escape transform_workspace_copy transform_plan_injection transform_unsupported mask_topology_borrow_escape mask_topology_unsupported color_ops_plan_injection color_ops_cube_injection color_ops_palette_injection color_ops_borrow_escape color_ops_unsupported contours_injection contours_mutation contours_unsupported watershed_borrow_escape watershed_unsupported; do
    if "$compiler" -c -preview=dip1000 "${include_paths[@]}" "${configuration_flags[@]}" \
        -of="$tmp/${check}.o" "tests/api_contract/${check}.d" \
        >"$tmp/${check}.out" 2>"$tmp/${check}.err"; then
        echo "ERROR: forbidden API/lifetime source unexpectedly compiled: $check" >&2
        exit 1
    fi
    if ! test -s "$tmp/${check}.err"; then
        echo "ERROR: missing compile diagnostic for $check" >&2
        exit 1
    fi
done
if [[ "$probe_configuration" == default ]]; then
    case "$(basename "$compiler")" in
        ldc*) io_version="--d-version=imageio_io" ;;
        *) io_version="-version=imageio_io" ;;
    esac
    compile_positive materialization "$io_version" tests/api_contract/materialization_positive.d
    if "$compiler" -c -preview=dip1000 "$io_version" "${include_paths[@]}" \
        -of="$tmp/native_escape.o" tests/api_contract/native_callback_escape.d \
        >"$tmp/native_escape.out" 2>"$tmp/native_escape.err"; then
        echo "ERROR: native inspection callback escaped" >&2
        exit 1
    fi
    test -s "$tmp/native_escape.err"
    echo "IMAGE_MATERIALIZATION_API=PASS; named safe owned/inspection paths and callback escape rejection"
fi
echo "M3_LEVELS_API_COMPILE=PASS; UFCS, image ranges, planar Engine and scoped negative contracts"
