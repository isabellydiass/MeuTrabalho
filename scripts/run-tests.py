#!/usr/bin/env python3
"""Run the XCTest source methods with local assertions when Xcode is absent."""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
subprocess.run(['swift', 'build', '--target', 'MeuTrabalhoImages'], cwd=root, check=True)
binpath = Path(subprocess.check_output(['swift', 'build', '--show-bin-path'], cwd=root, text=True).strip())
with tempfile.TemporaryDirectory(prefix='meu-trabalho-tests-') as directory:
    scratch = Path(directory)
    sources = []
    registrations = []
    for file in sorted((root / 'Tests').glob('*/*.swift')):
        text = file.read_text().replace('import XCTest', '').replace('@testable import MeuTrabalho\n', '')
        text = text.replace('@testable import MeuTrabalhoCore', 'import MeuTrabalhoCore').replace('@testable import MeuTrabalhoImages', 'import MeuTrabalhoImages')
        name = re.search(r'class (\w+): XCTestCase', text).group(1)
        target = scratch / file.name
        target.write_text(text)
        sources.append(str(target))
        for method in re.findall(r'func (test\w+)\(\)', text):
            registrations.append(f'let t{len(registrations)} = {name}(); LocalTests.run("{name}.{method}", t{len(registrations)}) {{ try t{len(registrations)}.{method}() }}')
    runner = scratch / 'Runner.swift'
    runner.write_text('import Foundation\n@main struct Runner { @MainActor static func main() {\n' + '\n'.join(registrations) + '\nprint("RESULT: \\(LocalTests.passed) passed, \\(LocalTests.failures) failures, \\(LocalTests.skipped) skipped")\nexit(LocalTests.failures == 0 ? 0 : 1)\n}}\n')
    objects = [str(p) for module in ['MeuTrabalhoCore', 'MeuTrabalhoImages'] for p in (binpath / (module + '.build')).glob('*.swift.o')]
    executable = scratch / 'LocalTests'
    subprocess.run(['swiftc', '-swift-version', '5', '-I', str(binpath / 'Modules'), str(root / 'Sources/MeuTrabalho/AppModel.swift'), str(root / 'scripts/TestAssertions.swift'), *sources, str(runner), *objects, '-lsqlite3', '-o', str(executable)], cwd=root, check=True)
    subprocess.run([str(executable)], cwd=root, check=True)
