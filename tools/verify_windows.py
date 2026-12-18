"""运行规则回归，并用 Godot 加载指定发行资源包进行键盘和键鼠回归。"""
import argparse, hashlib, json, subprocess, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def verify(godot, package):
    manifest = json.loads((package/'manifest.json').read_text('utf8'))
    for name, entry in manifest['files'].items():
        if hashlib.sha256((package/name).read_bytes()).hexdigest() != entry['sha256']:
            raise RuntimeError('候选文件校验失败 '+name)
    evidence = package.parent/('evidence-'+manifest['commit'][:7])
    evidence.mkdir(exist_ok=True)
    pack_args = ['--main-pack',str(package/'gonghui.pck'),'--resolution','1280x720']

    def run(name, args, markers):
        p = subprocess.run([godot,*args], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,timeout=180)
        log = p.stdout.decode('utf8',errors='replace')
        (evidence/(name+'.log')).write_text(log,'utf8',newline='\n')
        if p.returncode or 'ERROR:' in log or any(m not in log for m in markers):
            raise RuntimeError(name+'\n'+log[-2200:])
        print(name,log.strip().splitlines()[-1],flush=True)

    run('rules',['--headless','--script','res://tests/run_all.gd'],['"failed":0','"skipped":0','p8_release'])
    run('pack-ui',pack_args+['--script',str(ROOT/'tests/run_p7_ui.gd')],['checks=74 failed=0'])
    # 测试驱动在包外，所有 res:// 游戏资源来自导出包。
    with tempfile.TemporaryDirectory() as tmp:
        script = Path(tmp)/'route.gd'
        source = (ROOT/'tests/run_rescue_ui.gd').read_text('utf8')
        route = (ROOT/'tests/rescue_route.gd').as_posix()
        script.write_text(source.replace('res://tests/rescue_route.gd',route),'utf8')
        for name,args in [('pack-keyboard',['--','--keyboard']),('pack-mouse',[])]:
            run(name,pack_args+['--script',str(script),*args],['UI reload true','UI campaign endings true','UI withdraw and recruit true','UI guild true'])


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('godot')
    parser.add_argument('package',type=Path)
    args=parser.parse_args()
    verify(args.godot,args.package.resolve())
