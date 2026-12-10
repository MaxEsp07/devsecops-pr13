import json
import subprocess
import sys


try:
    scan = subprocess.run(
        ['detect-secrets', 'scan', *sys.argv[1:]], check=True,
        capture_output=True, text=True, encoding='utf-8',
    )
    results = json.loads(scan.stdout)['results']
    if not isinstance(results, dict):
        raise ValueError('unexpected results format')
    count = 0
    for path, findings in sorted(results.items()):
        for finding in findings:
            print(f"{path}:{finding['line_number']}: {finding['type']}")
            count += 1
except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError) as error:
    sys.exit(f'Secret scan failed: {error}')

print(f'Potential secrets: {count}')
sys.exit(1 if count else 0)
