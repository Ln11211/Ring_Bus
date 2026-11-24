#!/usr/bin/env python3
"""Bundle RTL in compile order, run sv_synth, and check DC diagnostics.

Keep the original logs and independently reject errors, unresolved references,
inferred latches, violated timing, or a missing fresh output netlist.
"""
import argparse
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser()
parser.add_argument('top', choices=[p.stem for p in (root / 'rtl').glob('*.sv') if p.stem != 'ring_bus_pkg'])
parser.add_argument('--period', type=float, default=5.0)
args = parser.parse_args()
out = root / 'build' / ('synth_' + args.top)
out.mkdir(parents=True, exist_ok=True)
sources = [(root / p.strip()) for p in (root / 'rtl/files.f').read_text().splitlines() if p.strip()]
if args.top == 'ring_node_stub': sources.append(root / 'rtl/ring_node_stub.sv')
(out / (args.top + '.sv')).write_text('\n'.join(p.read_text() for p in sources))
netlist = out / (args.top + '_gates.v')
netlist.unlink(missing_ok=True)
with (out / 'run.log').open('w') as log:
    result = subprocess.run([str(root / 'sv_synth'), args.top + '.sv', '--clkperiod', str(args.period),
                             '--clkname', 'clk', '--resetname', 'rst'], cwd=out,
                            stdout=log, stderr=subprocess.STDOUT)
report_path = out / 'synres.txt'
report = report_path.read_text() if report_path.exists() else ''
errors = re.findall(r'^\s*(?:Error|Fatal):.*$', report, re.M)
latches = re.findall(r'^.*\|\s*Latch\s*\|.*$', report, re.M)
violations = re.findall(r'^.*slack\s*\(VIOLATED\).*$', report, re.M)
loops = re.findall(r'^.*(?:combinational loop|combinational cycle).*$' , report, re.M | re.I)
unresolved = re.findall(r'^.*(?:unresolved references|Unable to resolve reference|Cannot find the design).*$', report, re.M)
slacks = re.findall(r'slack\s*\(MET\)\s+([-+\d.]+)', report)
failed = result.returncode != 0 or not netlist.exists() or bool(errors + latches + violations + loops + unresolved)
summary = ('FAIL' if failed else 'PASS') + ': synthesis ' + args.top
if slacks: summary += ', minimum reported slack ' + str(min(map(float, slacks))) + ' ns'
summary += '\n' + '\n'.join(errors + latches + violations + loops + unresolved) + '\n'
(out / 'checked_results.txt').write_text(summary)
print(summary, end='')
print('Reports:', out)
sys.exit(1 if failed else 0)
