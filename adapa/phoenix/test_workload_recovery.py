import csv
import hashlib
import importlib.util
import json
import sys
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import patch

path=Path(__file__).with_name("workload_recovery.py")
spec=importlib.util.spec_from_file_location("workload_recovery",path)
m=importlib.util.module_from_spec(spec)
sys.modules[spec.name]=m
spec.loader.exec_module(m)

class RecoveryTests(unittest.TestCase):
    def test_inventory_reuse_and_offline_plan(self):
        with patch.object(m,"run_cmd",side_effect=AssertionError("unexpected command")):
            r=m.plan()
        self.assertEqual(set(r["targets"]),set(m.APPS))
        self.assertFalse(r["network"])
    def test_unauthorized_no_side_effect(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"new"
            with self.assertRaises(ValueError):
                m.execute(next(iter(m.APPS)),Path("missing"),p,1,False)
            self.assertFalse(p.exists())
    def test_gates(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"receipt.json"
            def write(status):
                p.write_text(json.dumps({"schema":"adapa.phoenix.preflight/1","mode":"Audit","actions":[],
                    "readiness":{"status":status},"utc":datetime.now(timezone.utc).isoformat()}))
                with p.with_name("SHA256.csv").open("w",newline="") as f:
                    w=csv.writer(f);w.writerow(["File","SHA256"]);w.writerow([p.name,hashlib.sha256(p.read_bytes()).hexdigest()])
            with patch.object(m.shutil,"which",return_value="/test/tool"):
                write("HOLD")
                with self.assertRaises(ValueError): m.gate(p)
                write("PREFLIGHT_PASS")
                self.assertEqual(m.gate(p)["readiness"]["status"],"PREFLIGHT_PASS")
                p.write_text("{}")
                with self.assertRaises(ValueError): m.gate(p)
    def test_diagnosis_no_space_is_not_oom(self):
        notes=m.diagnose("no space left on device")
        self.assertEqual(len(notes),1)
        self.assertIn("space",notes[0])
if __name__=="__main__":
    unittest.main()
