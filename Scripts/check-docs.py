"""Check local guide links and compile marked Swift examples as external clients."""

import json
import re
import subprocess
import tempfile
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
PAGES = sorted(ROOT.glob("README*.md")) + sorted((ROOT / "docs").rglob("*.md"))
EXAMPLE = re.compile(r"<!-- swift-example -->\n```swift\n(.*?)\n```", re.DOTALL)


def headings(page):
    text = re.sub(r"^```.*?^```", "", page.read_text(), flags=re.MULTILINE | re.DOTALL)
    titles = re.findall(r"^#{1,6} (.+)$", text, re.MULTILINE)
    return {re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-") for title in titles}


def check_links():
    errors = []
    for page in PAGES:
        for link in re.findall(r"\]\(([^)\s]+)\)", page.read_text()):
            url = urlsplit(link)
            if url.scheme or url.netloc:
                continue
            target = page.parent / unquote(url.path) if url.path else page
            if not target.exists() or (url.fragment and unquote(url.fragment) not in headings(target)):
                errors.append(f"{page.relative_to(ROOT)}: {link}")
    if errors:
        raise SystemExit("Broken documentation links:\n" + "\n".join(errors))


def build_examples(package):
    names = []
    for page in PAGES:
        text = page.read_text()
        for match in EXAMPLE.finditer(text):
            name = f"Example{len(names) + 1}"
            names.append(name)
            source = package / "Sources" / name / "main.swift"
            source.parent.mkdir(parents=True)
            source.write_text(match[1] + "\n")
            line = text.count("\n", 0, match.start()) + 3
            print(f"{name}: {page.relative_to(ROOT)}:{line}", flush=True)
    if not names:
        raise SystemExit("No Swift examples found")

    manifest = f"""// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DocumentationExamples",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "Telescopium", path: {json.dumps(str(ROOT), ensure_ascii=False)})],
    targets: {json.dumps(names)}.map {{ name in
        .executableTarget(
            name: name,
            dependencies: [.product(name: "Telescopium", package: "Telescopium")],
            swiftSettings: [.enableUpcomingFeature("MemberImportVisibility")]
        )
    }}
)
"""
    (package / "Package.swift").write_text(manifest)
    subprocess.run(["swift", "build", "--package-path", str(package)], check=True)


if __name__ == "__main__":
    check_links()
    with tempfile.TemporaryDirectory(prefix="telescopium-docs-") as directory:
        build_examples(Path(directory))
