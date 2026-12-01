#!/usr/bin/env python3
"""Independent byte/CSV verification of synthetic artifacts produced through the UI."""
import csv
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import zipfile
import unicodedata

base = Path(__file__).resolve().parents[1]
gui = base / "build/casework-gui"
fixtures = base / "build/casework-fixtures"
evidence = base / "docs/verification/CASEWORK-20261010"
results = []

def digest(path):
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()

def check(case_id, name, action):
    try:
        action()
        results.append(dict(id=case_id, name=name, status="PASS", detail=""))
    except Exception as error:
        results.append(dict(id=case_id, name=name, status="FAIL", detail=str(error)))

def require(condition, message):
    if not condition:
        raise AssertionError(message)

def manifest():
    with (gui / "stored-danh-muc.csv").open(newline="", encoding="utf-8") as stream:
        rows = list(csv.DictReader(stream))
    with zipfile.ZipFile(fixtures / "stored.zip") as archive:
        paths = {item.filename.rstrip("/") for item in archive.infolist()}
    require({row["Đường dẫn trong archive"] for row in rows} == paths, "Manifest entry set differs")
    require(all(row["SHA-256 archive"] == digest(fixtures / "stored.zip") for row in rows), "Source hash differs")
    require(any(row["Đường dẫn trong archive"].startswith(".") for row in rows), "Hidden file missing")
    require(any("._" in row["Đường dẫn trong archive"] for row in rows), "AppleDouble missing")
    require(any("\n" in row["Đường dẫn trong archive"] for row in rows), "Embedded newline missing")

def txt():
    text = (gui / "stored-danh-muc.txt").read_text(encoding="utf-8")
    require(digest(fixtures / "stored.zip") in text, "TXT source hash missing")
    require("1.1 (3)" in text and "._metadata" in text and "+07:00" in text, "TXT metadata missing")

def extracted():
    with zipfile.ZipFile(fixtures / "stored.zip") as archive:
        for item in archive.infolist():
            path = gui / "stored" / item.filename
            require(path.is_dir() if item.is_dir() else path.read_bytes() == archive.read(item), f"Extracted bytes differ: {item.filename!r}")

def report_hashes():
    with (gui / "stored-ket-qua.csv").open(newline="", encoding="utf-8") as stream:
        rows = list(csv.DictReader(stream))
    require(len(rows) == 9, "Expected explicit entries and two implicit parent folders")
    for row in rows:
        require(row["Kết quả mục"] == "Đã giải nén", "Unexpected item status")
        if row["Loại"] == "Tệp":
            require(row["SHA-256 tệp kết quả"] == digest(row["Đích thực tế"]), "Output hash differs")

def aes():
    tool = shutil.which("7zz") or shutil.which("7z")
    require(tool, "Missing independent 7-Zip engine")
    source = gui / "gui-aes.zip"
    output = gui / "independent-aes"
    output.mkdir(exist_ok=True)
    password = "GUI-Test-2026"  # Synthetic test password, never a user's credential.
    test = subprocess.run([tool, "t", str(source), "-p" + password], text=True, capture_output=True)
    require(test.returncode == 0 and "Everything is Ok" in test.stdout, "Independent AES integrity failure")
    run = subprocess.run([tool, "x", str(source), "-p" + password, "-y", "-o" + str(output)], text=True, capture_output=True)
    require(run.returncode == 0, "Independent AES extraction failure")
    # 7-Zip sanitizes a newline in an extracted filename to '_'. Check raw ZIP
    # metadata for names, and the complete multiset of file hashes for bytes.
    expected_files = []
    expected_names = set()
    for directory, folders, files in os.walk(gui / "stored"):
        relative = Path(directory).relative_to(gui)
        expected_names.add(str(relative).rstrip("/") + "/")
        for name in files:
            expected_files.append(digest(Path(directory) / name))
            expected_names.add(str(relative / name))
    with zipfile.ZipFile(source) as archive:
        normalize = lambda value: unicodedata.normalize("NFC", value)
        require({normalize(value) for value in archive.namelist()} == {normalize(value) for value in expected_names}, "AES raw ZIP names differ")
    actual_files = [digest(Path(directory) / name) for directory, folders, files in os.walk(output) for name in files]
    require(Counter(expected_files) == Counter(actual_files), "Independent AES byte set differs")

def sources():
    baseline = json.loads((gui / "sources-before.json").read_text())
    require(all(digest(fixtures / name) == value for name, value in baseline.items()), "Source archive changed during GUI tests")

check("I01", "GUI CSV parsed independently with raw names and source hash", manifest)
check("I02", "GUI TXT UTF-8 metadata and timezone", txt)
check("I03", "GUI full extraction matches Python ZIP bytes and empty folders", extracted)
check("I04", "GUI result report hashes match independently read output bytes", report_hashes)
check("I05", "GUI-created AES ZIP integrity and output bytes verified by 7-Zip", aes)
check("I06", "All received GUI archive fixtures remain byte-identical", sources)
evidence.mkdir(parents=True, exist_ok=True)
(evidence / "independent-gui-results.json").write_text(json.dumps(results, ensure_ascii=False, indent=2) + "\n")
for result in results:
    print(result["status"], result["id"], result["name"], result["detail"])
raise SystemExit(1 if any(result["status"] == "FAIL" for result in results) else 0)
