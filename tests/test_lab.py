"""Offline tests only. No external commands, VM, SMB or restic access."""
import csv
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import analyze_results as metrics
import snapshot_info as snapshots
import verify_restore as check


class VerificationTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        for folder in ["Meta", "Work", "Protected"]:
            (self.root / folder).mkdir()
        self.manifest = self.root / "Meta/manifest.csv"
        (self.root / "Meta/source_utc.txt").write_text("2026-01-01T00:00:00.1234567Z\n", encoding="utf-8-sig")
        (self.root / "Meta/folder-acl.csv").write_text(
            '"part","Owner","Sddl"\n"Work","owner","O:SY"\n"Protected","owner","O:SY"\n',
            encoding="utf-8-sig")
        with self.manifest.open("w", encoding="utf-8-sig", newline="") as stream:
            writer = csv.writer(stream, quoting=csv.QUOTE_ALL)
            writer.writerow(check.COLUMNS)
            for name in sorted(check.FIXTURES):
                file = self.root / name
                file.write_bytes(b"LAB29 TEST")
                writer.writerow([name, file.stat().st_size, check.digest(file).upper()])
        self.trusted = check.digest(self.manifest)
        self.file = self.root / "Work/asset-001.txt"

    def report(self):
        return check.verify(self.root, self.manifest, self.trusted)

    def test_bom_and_clean_inventory(self):
        report = self.report()
        self.assertEqual((report["matched"], report["checksum_pct"], report["inventory_ok"]), (21, 100, True))
        self.assertTrue(report["source_utc"].endswith("1234567Z"))

    def test_rename_missing_extra_and_hash(self):
        self.file.rename(self.file.with_suffix(".labdemo"))
        (self.root / "Protected/sentinel.txt").write_bytes(b"LAB29 FAIL")
        report = self.report()
        self.assertEqual(report["missing"], ["Work/asset-001.txt"])
        self.assertEqual(report["extra"], ["Work/asset-001.labdemo"])
        self.assertEqual(report["mismatch"], ["Protected/sentinel.txt"])
        self.assertEqual(report["matched"], 19)
        self.assertFalse(report["inventory_ok"])

    def test_extra_with_all_hashes_correct(self):
        (self.root / "Work/extra").touch()
        with redirect_stdout(io.StringIO()) as stdout:
            self.assertEqual(check.main([str(self.root), str(self.manifest)]), 1)
        self.assertEqual(json.loads(stdout.getvalue())["checksum_pct"], 100)

    def test_wrong_size_even_if_sha_matches(self):
        data = self.manifest.read_bytes().replace(b'"10"', b'"11"', 1)
        self.manifest.write_bytes(data)
        self.assertEqual(check.verify(self.root, self.manifest)["matched"], 20)

    def test_tampered_metadata(self):
        self.manifest.write_bytes(self.manifest.read_bytes() + b"\n")
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            self.report()

    def test_non_utc_source_refused(self):
        (self.root / "Meta/source_utc.txt").write_text("2026-01-01T00:00:00+07:00", encoding="utf8")
        with self.assertRaisesRegex(ValueError, "UTC"):
            self.report()

    def test_acl_header_only_duplicate_and_missing_owner(self):
        acl = self.root / "Meta/folder-acl.csv"
        for body in ["", "Work,A,B\nWork,A,B\n", "Work,,B\nProtected,A,B\n"]:
            with self.subTest(body=body), self.assertRaisesRegex(ValueError, "ACL"):
                acl.write_text("part,Owner,Sddl\n" + body, encoding="utf-8-sig")
                self.report()

    def test_external_baseline_cannot_mask_bad_embedded_manifest(self):
        with tempfile.TemporaryDirectory() as temp:
            external = Path(temp).resolve() / "B0-manifest.csv"
            external.write_bytes(self.manifest.read_bytes())
            self.manifest.write_bytes(self.manifest.read_bytes() + b"\n")
            with self.assertRaisesRegex(ValueError, "Embedded manifest"):
                check.verify(self.root, external, self.trusted)

    def test_invalid_and_duplicate_rows(self):
        data = self.manifest.read_bytes()
        for invalid in [b"", data + data.splitlines()[-1], data.replace(b"Work/", b"../"),
                        data.replace(b'"10"', b'"-1"'), data.replace(b"sha256", b"h")]:
            self.manifest.write_bytes(invalid)
            with self.assertRaises(ValueError):
                check.read_manifest(self.manifest)

    def test_unexpected_subdirectory(self):
        (self.root / "Work/subdir").mkdir()
        with self.assertRaises(ValueError):
            self.report()

    def test_missing_folder_is_blocked(self):
        (self.root / "Protected").rename(self.root / "elsewhere")
        with redirect_stderr(io.StringIO()):
            self.assertEqual(check.main([str(self.root), str(self.manifest)]), 2)

    def test_link_refused_without_following(self):
        with patch.object(check.stat, "S_ISLNK", return_value=True):
            with self.assertRaisesRegex(ValueError, "link"):
                check.check_type(self.file)

    def test_unexpected_root_entry_in_staging(self):
        (self.root / "other").touch()
        with self.assertRaises(ValueError):
            self.report()


class SnapshotTests(unittest.TestCase):
    row = dict(id="f" * 64, tags=["R001-B0"], paths=["/srv/lab-backup/staging/R001-B0"])

    def test_summary_to_full_id(self):
        prefix = snapshots.backup_id(['{"message_type":"summary","snapshot_id":"ffffffff"}'])
        self.assertEqual(snapshots.select([self.row], "R001-B0", prefix), self.row["id"])

    def test_forbid_latest_wrong_tag_path_ambiguity(self):
        for rows, prefix in [([self.row], "latest"), ([self.row], "a"*8),
                             ([self.row, self.row], "f"*8), ([dict(self.row, tags=[])], "f"*8),
                             ([dict(self.row, paths=["/"])], "f"*8)]:
            with self.assertRaises(ValueError):
                snapshots.select(rows, "R001-B0", prefix)

    def test_empty_summary(self):
        with self.assertRaises(ValueError):
            snapshots.backup_id([])

    def test_tag_must_be_list_of_exact_strings(self):
        for tags in ["R001-B0-other", ["R001-B0-other"], ["R001-B0", 42], {"R001-B0": 1}]:
            with self.subTest(tags=tags), self.assertRaises(ValueError):
                snapshots.select([dict(self.row, tags=tags)], "R001-B0", "f"*8)

    def test_malformed_or_failed_backup(self):
        summary = '{"message_type":"summary","snapshot_id":"ffffffff"}'
        for lines in [[summary, summary], ['{"message_type":"error"}', summary],
                      ['{"message_type":"summary"}'], ["null"], ["[]"]]:
            with self.subTest(lines=lines), self.assertRaises(ValueError):
                snapshots.backup_id(lines)


class TimelineTests(unittest.TestCase):
    def read(self, lines):
        stream = io.StringIO(",".join(metrics.HEADER) + "\n" + "\n".join(lines))
        return {k: metrics.summarize(k, v) for k, v in metrics.read_runs(stream).items()}

    def test_order_precision_and_per_run(self):
        result = self.read([
            "R001,2026-01-01T00:00:17Z,TV2,T_detect,OK,E05",
            "R001,2026-01-01T00:00:20Z,TV1,CONTAINED,PASS,E08",
            "R001,2026-01-01T00:00:11.0000001Z,TV2,IMPACT,OK,E05",
            "R001,2026-01-01T00:00:12Z,TV2,IMPACT,OK,E05",
            "R001,2026-01-01T00:00:01.0000001Z,TV3,SOURCE_CLEAN,OK,E06",
            "R001,2026-01-01T00:01:11.0000001Z,TV2,USABLE,OK,E09",
            "R002,2026-01-01T00:00:11Z,TV2,IMPACT,BLOCKED,E05"])
        r = result["R001"]
        self.assertEqual([r[k] for k in ["detection_latency_s", "containment_latency_s", "rpo_s", "rto_s"]],
                         [5.9999999, 3, 10, 60])
        self.assertEqual(result["R002"]["rto_s"], "NA")

    def test_missing_evidence_and_missing_time(self):
        r = self.read(["R001,NA,TV2,IMPACT,OK,E05",
                       "R001,2026-01-01T00:00:01Z,TV2,DETECT,OK,NA"])["R001"]
        self.assertEqual((r["detection_latency_s"], r["impact_pct"], r["blocked_ops"]), ("NA",)*3)

    def test_unique_paths_and_explicit_zero(self):
        event = (1, "AFFECTED", "Work/asset-001.txt")
        r = metrics.summarize("R001", [event, event, (2, "INVENTORY_COMPLETE", "OK"),
                                         (2, "NEW_FILES", "0"), (2, "MISSING_UPDATES", "1")])
        self.assertEqual((r["affected_assets"], r["impact_pct"], r["new_files"], r["missing_updates"]),
                         (1, 4.76, 0, 1))

    def test_restore_requires_acl_access_and_no_extra(self):
        events = [(1, "RESTORE_MATCHED", "21"), (2, "ACL_VERIFIED", "OK"), (3, "ACCESS_VERIFIED", "PASS")]
        for extra, expected in [("1", "INCOMPLETE"), ("0", "YES")]:
            r = metrics.summarize("R001", events + [(1, "RESTORE_EXTRA", extra)])
            self.assertEqual(r["restore_verified"], expected)
        self.assertEqual(metrics.summarize("R001", events[:1] + [(1, "RESTORE_EXTRA", "0")])
                         ["restore_verified"], "INCOMPLETE")

    def test_clock_and_bad_count(self):
        with self.assertRaises(ValueError):
            metrics.timestamp("2026-01-01T07:00:00+07:00")
        with self.assertRaises(ValueError):
            metrics.summarize("R001", [(2, "IMPACT", "OK"), (1, "DETECT", "OK")])
        with self.assertRaises(ValueError):
            metrics.summarize("R001", [(1, "RESTORE_MATCHED", "22")])

    def test_conflicting_permissions_cannot_produce_pass(self):
        for check_name in ("ACL_VERIFIED", "ACCESS_VERIFIED"):
            with self.subTest(name=check_name), self.assertRaisesRegex(ValueError, "conflicting"):
                metrics.summarize("R001", [(3, check_name, "FAIL"), (3, check_name, "PASS")])

    def test_usable_before_access_check_or_failed_recovery(self):
        events = [(1, "IMPACT", "OK"), (2, "USABLE", "OK"), (3, "ACL_VERIFIED", "FAIL")]
        self.assertEqual(metrics.summarize("R001", events)["rto_s"], "NA")
        events += [(4, "ACL_VERIFIED", "OK"), (5, "ACCESS_VERIFIED", "OK")]
        self.assertEqual(metrics.summarize("R001", events)["rto_s"], "NA")
        events += [(6, "USABLE", "OK")]
        self.assertEqual(metrics.summarize("R001", events)["rto_s"], 5)
        self.assertEqual(metrics.summarize("R001", events + [(3, "RESTORE_EXTRA", "1")])["rto_s"], "NA")

    def test_unverified_asset_does_not_become_zero(self):
        row = self.read(["R001,2026-01-01T00:00:00Z,TV2,AFFECTED,Work/asset-001.txt,NA",
                         "R001,2026-01-01T00:00:01Z,TV2,INVENTORY_COMPLETE,OK,E05"])["R001"]
        self.assertEqual(row["impact_pct"], "NA")

    def test_empty_template_and_cli(self):
        template = Path(__file__).resolve().parents[1] / "docs/06-incident-timeline.csv"
        with redirect_stdout(io.StringIO()) as stdout:
            self.assertEqual(metrics.main([str(template), "--json"]), 0)
        self.assertEqual(json.loads(stdout.getvalue()), [])
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "timeline.csv"
            path.write_text(template.read_text(encoding="utf8").strip() +
                            "\nR001,2026-01-01T00:00:00Z,TV2,AFFECTED,NA,E05\n"
                            "R001,2026-01-01T00:00:01Z,TV2,DETECT,OK,E05\n", encoding="utf-8-sig")
            with redirect_stdout(io.StringIO()) as stdout:
                self.assertEqual(metrics.main([str(path)]), 0)
            row = next(csv.DictReader(io.StringIO(stdout.getvalue())))
            self.assertEqual((row["run_id"], row["impact_pct"], row["detection_latency_s"]),
                             ("R001", "NA", "NA"))


class TemplateTests(unittest.TestCase):
    def test_matrix_and_evidence_headers(self):
        docs = Path(__file__).resolve().parents[1] / "docs"
        with (docs / "05-test-matrix.csv").open(encoding="utf-8-sig", newline="") as stream:
            reader = csv.DictReader(stream)
            self.assertEqual(reader.fieldnames,
                             "run_id,test_id,mode,expected,observed,status,evidence_before,evidence_after,notes".split(","))
            rows = list(reader)
        self.assertEqual([r["test_id"] for r in rows], [f"TC{i:02}" for i in range(1, 13)])
        self.assertTrue(all(None not in row and None not in row.values() and not row["status"] for row in rows))
        self.assertEqual((docs / "09-evidence-index.csv").read_text(encoding="utf-8-sig").strip(),
                         "evidence_id,run_id,source,collector,utc,path,sha256")


if __name__ == "__main__":
    unittest.main()
