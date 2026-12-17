"""Generate a local two-point profile using labelled bench ADC observations."""
import argparse
from pathlib import Path
import re
def readings(path):
    s = Path(path).read_text(encoding='utf-8')
    values = [int(n) for n in re.findall(r'\badc=(-?\d+)\b',s)] if 'adc=' in s else [int(n) for n in s.split()]
    if len(values) < 10 or min(values) <= 0 or max(values) >= 4095:
        raise ValueError('Collect at least 10 samples per condition without ADC clipping or missing values.')
    return values
def profile(a,b):
    direction = 1 if sum(a)/len(a) < sum(b)/len(b) else -1
    dry, wet = max(x*direction for x in a), min(x*direction for x in b)
    spread = max(max(a)-min(a),max(b)-min(b))
    if wet-dry <= max(2,spread):
        raise ValueError('Overlapping or unstable samples. Inspect the probe, repeat measurement.')
    step = (wet-dry)//3
    return (dry+step)*direction, (wet-step)*direction
if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dry')
    parser.add_argument('wet')
    parser.add_argument('--out',type=Path,default=Path(__file__).resolve().parent.parent/'stick/esp32_smart/Water.local.h')
    args = parser.parse_args()
    d,w = profile(readings(args.dry),readings(args.wet))
    with args.out.open('x') as f:
        f.write(f'#pragma once\n#define SW_CALIBRATED 1\n#define SW_DRY_EDGE {d}\n#define SW_WET_EDGE {w}\n')
    print('Dry boundary', d, 'wet boundary', w, 'written to', args.out)
