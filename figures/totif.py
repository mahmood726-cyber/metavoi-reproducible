"""Convert the three figure PNGs to verified RGB LZW TIFFs (requires Pillow)."""
import json
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent

def main():
    output = ROOT / 'tif'
    output.mkdir(exist_ok=True)
    checks = []
    for name in ('fig1', 'fig2', 'fig3'):
        with Image.open(ROOT / 'png' / (name + '.png')) as image:
            rgb = image.convert('RGB')
            if rgb.width > 3000:
                rgb = rgb.resize((3000, max(1, round(rgb.height * 3000 / rgb.width))), Image.Resampling.LANCZOS)
            target = output / (name + '.tif')
            rgb.save(target, compression='tiff_lzw', dpi=(300, 300))
        with Image.open(target) as verified:
            verified.load()
            # A4 (2026-10-31): Pillow returns IFDRational resolutions; convert for JSON.
            dpi = tuple(float(v) for v in verified.info.get('dpi', ()))
            compression = verified.info.get('compression')
            if verified.mode != 'RGB' or compression != 'tiff_lzw' or dpi != (300, 300) or verified.width > 3000:
                raise ValueError('TIFF verification failed: ' + name)
            checks.append(dict(file='figures/tif/' + target.name, mode=verified.mode,
                               compression=compression, dpi=dpi, size=verified.size, passed=True))
    (ROOT / 'tif_check.json').write_text(json.dumps(checks, indent=2) + '\n', encoding='utf-8')
    print('TIFF PASS')

if __name__ == '__main__':
    main()
