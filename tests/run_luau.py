"""Run the same offline fixtures in the Luau CLI, which has no io.open."""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile


def chunks(source, walker):
    def block(name):
        return source.split("local " + name + "=[====[", 1)[1].split("]====]", 1)[0]

    simulation, storage = block("simulation"), block("storeFixture")
    suites = re.findall(
        r'^(execute|extra)\("([^"]+)",\[====\[(.*?)\]====\]\)',
        source, re.MULTILINE | re.DOTALL,
    )
    if len(suites) < 7 or len(suites) != len(re.findall(r"^(?:execute|extra)\(", source, re.MULTILINE)):
        raise ValueError("Test layout changed. Check the fixture extraction.")
    for mode, name, suite in suites:
        fixture = storage if mode == "extra" else ""
        yield name, "\n".join((simulation, fixture, walker, suite))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--luau", default="luau", help="Luau CLI executable")
    args = parser.parse_args()
    root = Path(__file__).resolve().parent
    source = (root / "AutoWalker.spec.lua").read_text(encoding="utf-8")
    walker = (root.parent / "AutoWalker.lua").read_text(encoding="utf-8")
    with tempfile.TemporaryDirectory() as folder:
        for number, (name, code) in enumerate(chunks(source, walker)):
            print(name, flush=True)
            path = Path(folder) / f"suite{number}.luau"
            path.write_text(code, encoding="utf-8")
            subprocess.run([args.luau, str(path)], check=True)


if __name__ == "__main__":
    main()
