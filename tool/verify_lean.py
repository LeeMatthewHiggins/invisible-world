"""Build the mathematical proofs and kernel-check current Dart trace certificates."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FORMAL = ROOT / "formal"


def executable(name, supplied=None):
    candidate = supplied or shutil.which(name)
    if candidate is None and name == "lake":
        standard = Path.home() / ".elan" / "bin" / "lake"
        if standard.is_file():
            candidate = str(standard)
    if candidate is None:
        raise SystemExit(f"{name} is not on PATH; pass --{name} /path/to/{name}")
    return candidate


def run(command, cwd=FORMAL, env=None):
    subprocess.run(command, cwd=cwd, env=env, check=True)


def check_rejection(lake, directory, label, declaration, expected_message):
    source = directory / f"{label}.lean"
    source.write_text(
        "import InvisibleWorld\nimport AuditTools\n"
        "namespace InvisibleWorld.AuditControl\n"
        + declaration
        + "\nend InvisibleWorld.AuditControl\n#audit_qi_proofs\n"
    )
    result = subprocess.run(
        [lake, "env", "lean", "-DwarningAsError=true", str(source)],
        cwd=FORMAL, text=True, capture_output=True,
    )
    output = result.stdout + result.stderr
    if result.returncode == 0 or expected_message not in output:
        raise SystemExit(f"Proof-audit negative control failed: {label}\n{output}")
    print(f"Audit rejected {label} as expected.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--proofs-only", action="store_true", help="Skip Flutter trace export")
    parser.add_argument("--lake", help="Lake executable")
    parser.add_argument("--flutter", help="Flutter executable")
    args = parser.parse_args()
    lake = executable("lake", args.lake)
    run([lake, "build", "InvisibleWorld", "AuditTools"])
    run([lake, "env", "lean", "-DwarningAsError=true", "Check.lean"])
    with tempfile.TemporaryDirectory(prefix="audit-", dir=FORMAL / ".lake") as scratch:
        directory = Path(scratch)
        check_rejection(lake, directory, "unfinished_proof",
                        "theorem claim : False := by sorry", "declaration uses `sorry`")
        check_rejection(lake, directory, "custom_axiom",
                        "axiom postulate : False\ntheorem claim : False := postulate",
                        "Unapproved axiom")
        check_rejection(lake, directory, "native_evaluation",
                        "set_option trustEvalAsAxioms true in\n"
                        "theorem claim : (List.range 12).length = 12 := by native_decide",
                        "Unapproved axiom")
    if args.proofs_only:
        return
    flutter = executable("flutter", args.flutter)
    generated = FORMAL / "Generated" / "DartCases.lean"
    generated.unlink(missing_ok=True)
    export_env = os.environ.copy()
    export_env["LEAN_CASES_OUTPUT"] = str(generated)
    run([flutter, "test", "tool/export_lean_cases_test.dart", "--reporter", "expanded"],
        ROOT, env=export_env)
    # The exporter has its own fixture/coverage assertions. This additionally
    # prevents a missing or empty generated module silently passing Lean.
    cases = sum(line.startswith("theorem trace_") for line in generated.read_text().splitlines())
    if cases < 100:
        raise SystemExit(f"Expected at least 100 current Dart certificates, found {cases}")
    run([lake, "env", "lean", "-DwarningAsError=true", "Generated/DartCases.lean"])
    print(f"Verified mathematical proofs and {cases} current Dart trace certificates.", flush=True)


if __name__ == "__main__":
    main()
