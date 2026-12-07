#!/usr/bin/env python3
"""Challenge example extraction independently of compiler end-location bugs."""
import importlib.util,unittest
from pathlib import Path
spec=importlib.util.spec_from_file_location('ranges',Path(__file__).with_name('normalize-ddoc-unittests.py'));m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class Ranges(unittest.TestCase):
 def test_following_declaration_is_excluded(self):
  source='/// Example\n@safe unittest\n{\n assert(true);\n}\n/++ next +/\nvoid next() { assert(false); }\n'
  self.assertEqual(m.body_end(source,2),(5,1))
 def test_braces_in_comments_and_literals(self):
  source='unittest {\n string a="} \\\" {"; auto b=`{ }`; char c=\'}\';\n /+ } /+ { +/ +/ /* } */ // }\n if(true) { assert(true); }\n}\nvoid next() {}'
  self.assertEqual(m.body_end(source,1),(5,1))
 def test_raw_strings(self):
  self.assertEqual(m.body_end('unittest { auto a=r"\\"; }\nvoid next() {}',1),(1,25))
 def test_same_line_following_declaration_fails_closed(self):
  with self.assertRaises(ValueError):m.body_end('unittest {} void next() {}',1)
 def test_same_line_trailing_brace_comment_fails_closed(self):
  with self.assertRaises(ValueError):m.body_end('unittest {} // }',1)
 def test_stale_anchor_fails_closed(self):
  with self.assertRaises(ValueError):m.body_end('void next() {}\nunittest {}',1)
  with self.assertRaises(ValueError):m.body_end('unittest {}',1,7)
 def test_missing_body_fails_closed(self):
  with self.assertRaises(ValueError):m.body_end('unittest;',1)
 def test_missing_close_fails_closed(self):
  with self.assertRaises(ValueError):m.body_end('unittest {',1)
if __name__=='__main__':unittest.main()
