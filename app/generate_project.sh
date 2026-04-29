#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
xcodegen generate

python3 - <<'PY'
from pathlib import Path
import re

project = Path("AgentUsesComputer.xcodeproj/project.pbxproj")
text = project.read_text()

package_match = re.search(
    r'([A-F0-9]{24}) /\* XCLocalSwiftPackageReference "\.\./cli" \*/ = \{\n\s+isa = XCLocalSwiftPackageReference;\n\s+relativePath = \.\./cli;\n\s+\};',
    text,
)
product_match = re.search(
    r'([A-F0-9]{24}) /\* AgentCore \*/ = \{\n\s+isa = XCSwiftPackageProductDependency;\n(?!\s+package =)\s+productName = AgentCore;\n\s+\};',
    text,
)

if package_match and product_match:
    package_id = package_match.group(1)
    product_block = product_match.group(0)
    patched_block = product_block.replace(
        "isa = XCSwiftPackageProductDependency;\n",
        f"isa = XCSwiftPackageProductDependency;\n\t\t\tpackage = {package_id} /* XCLocalSwiftPackageReference \"../cli\" */;\n",
    )
    text = text.replace(product_block, patched_block)
    project.write_text(text)
PY
