"""用本地 sprite-gen 将单个棋子的动作原画制成透明图集。"""

import argparse
import json
import re
import shutil
from pathlib import Path
from tempfile import TemporaryDirectory

from PIL import Image
from sprite_gen.cli import main as sprite_gen


def run_tool(*args):
    if sprite_gen([str(arg) for arg in args]):
        raise SystemExit(f'sprite-gen {args[0]} 失败')


def build_atlas(args, work):
    cuts = work / 'cuts'
    run = work / 'atlas'
    names = [f'pose-{index:04d}' for index in range(len(args.offsets))]
    run_tool(
        'slice-sheet', '--sheet', args.sheet, '--out-dir', cuts,
        '--grid', args.grid, '--names', ','.join(names), '--chroma-key', args.chroma_key,
        '--cell-width', 240, '--cell-height', 216, '--baseline-y', 192,
        '--target-height', 184, '--scale', 'sheet', '--fit', 'contain',
    )
    for name, dx in zip(names, args.offsets):
        if not dx:
            continue
        path = cuts / f'{name}.png'
        with Image.open(path) as frame:
            left, _, right, _ = frame.getbbox()
            if left + dx < 0 or right + dx > frame.width:
                raise SystemExit(f'{name} 横移 {dx} 像素会裁掉角色，请减小偏移量')
            aligned = Image.new('RGBA', frame.size)
            aligned.paste(frame, (dx, 0))
        aligned.save(path)

    run_tool('unpack-atlas', '--pngs-dir', cuts, '--state-name', args.state, '--out-dir', run)
    request_path = run / 'sprite-request.json'
    request = json.loads(request_path.read_text(encoding='utf-8'))
    request['character']['id'] = args.character
    request['states'][args.state].update(action=args.state, fps=args.fps, loop=args.loop)
    request_path.write_text(json.dumps(request, indent=2), encoding='utf-8')
    run_tool('compose-atlas', '--run-dir', run)

    # 仅发布可移植的成品，工作目录中的中间记录包含临时绝对路径。
    result = work / 'result'
    result.mkdir()
    for name in ('sprite-sheet-alpha.png', 'manifest.json', 'sprite-sheet-alpha.report.json'):
        shutil.copyfile(run / name, result / name)
    result.rename(args.out_dir)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sheet', required=True, type=Path)
    parser.add_argument('--out-dir', required=True, type=Path, help='新的成品目录')
    parser.add_argument('--character', required=True, help='棋子模板 ID，例如 char.guard')
    parser.add_argument('--state', required=True, help='动作名，例如 attack')
    parser.add_argument('--grid', default='3x2', help='列数x行数，按从左到右、从上到下的顺序播放')
    parser.add_argument('--chroma-key', default='magenta', help='magenta、green、#RRGGBB 或 none')
    parser.add_argument('--fps', type=int, default=8)
    parser.add_argument('--loop', action='store_true')
    parser.add_argument('--offsets', type=int, nargs='+', help='切帧后各帧水平偏移像素，右为正')
    args = parser.parse_args()
    if not args.sheet.is_file():
        parser.error('找不到动作原画')
    if args.out_dir.exists() or args.out_dir.is_symlink():
        parser.error('成品目录已存在，请换用新目录')
    if not re.fullmatch(r'[a-zA-Z0-9_-]+', args.state):
        parser.error('动作名只能包含字母、数字、下划线和连字符')
    if not re.fullmatch(r'[1-9][0-9]*x[1-9][0-9]*', args.grid) or args.fps <= 0:
        parser.error('请使用正整数帧率和有效网格，例如 3x2')
    cols, rows = map(int, args.grid.split('x'))
    with Image.open(args.sheet) as source:
        if cols > source.width or rows > source.height:
            parser.error('网格超过原画像素尺寸')
    if args.offsets is None:
        args.offsets = [0] * (cols * rows)
    if len(args.offsets) != cols * rows:
        parser.error('偏移量数量必须等于格子数量')
    args.out_dir.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.out_dir.parent) as folder:
        build_atlas(args, Path(folder))
    print(f'已生成 {args.out_dir.resolve()}')


if __name__ == '__main__':
    main()
