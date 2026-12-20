"""从 Git 提交导出 Windows x64 包。构建目录位于 build/。"""
import argparse, hashlib, json, re, subprocess, tempfile, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, text=True).strip()

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def build(godot, ref):
    commit = git('rev-parse','--verify',ref+'^{commit}')
    engine = subprocess.check_output([godot,'--version'],text=True).strip()
    if not engine.startswith('4.8.stable.'): raise RuntimeError(engine)
    out = ROOT/'build'
    out.mkdir(exist_ok=True)
    (out/'.gdignore').touch()
    work = Path(tempfile.mkdtemp(prefix='p8-'))
    source = work/'project'
    with zipfile.ZipFile(archive_source(work,commit)) as archive:
        archive.extractall(source)
    config = source/'project.godot'
    text = config.read_text('utf8')
    # 发行项目没有编辑器插件、测试框架或 MCP 自动加载项。
    text = re.sub(r'^\[editor_plugins\]\n.*?(?=^\[|\Z)|^_mcp_game_helper=.*?\n','',text,flags=re.M|re.S)
    config.write_text(text,'utf8')
    version = re.search(r'config/version="([\d.]+-demo)"',text)[1]
    name = f'gonghui-{version}-windows-x64-{commit[:7]}'
    dest = work/name
    dest.mkdir()
    def run(label,*args):
        log = out/(label+'.log')
        with log.open('wb') as f:
            result=subprocess.run([godot,'--headless','--path',str(source),*args],stdout=f,stderr=subprocess.STDOUT,timeout=180)
        data = log.read_text('utf8',errors='replace')
        if result.returncode or re.search('^(?:SCRIPT )?ERROR:',data,re.M): raise RuntimeError(str(log))
    run('import','--import')
    run('export','--export-release','Windows x64',str(dest/'gonghui.exe'))
    run('licenses','--script',str(ROOT/'tools/engine_notices.gd'),'--',str(dest/'Godot-LICENSES.txt'))
    pack = (dest/'gonghui.pck').read_bytes()
    for path in (b'addons/godot_ai',b'_mcp_game_helper',b'tests/run_',b'_bmad-output'):
        if path in pack: raise RuntimeError(f'Unexpected {path}')
    (dest/'使用说明.txt').write_text(f'''冒险者公会  {version}    Windows x64 内部测试版
请解压整个目录，保持 gonghui.exe 和 gonghui.pck 在同一目录，运行 gonghui.exe。
N 新游戏，O 继续，方向键选择，Enter 确认，Esc 返回，P 暂停，F1 手册，Tab 记录，Z 跳过动画。
C 切换手动槽，Ctrl+S 保存，Ctrl+L 读取。新建和读取决定自动档归属，手动另存不改变自动档。暂停可查看归属。
本地进度位于 %APPDATA%\\Godot\\app_userdata\\gonghui-0.8-demo。新版本与旧项目用户数据目录隔离，不会自动迁移旧项目存档。
旧共用自动档对应自动档 1。兼容结构与内容版本 1 的同规则战役，无法读取的文件请保留。
本包未签名。未接入 Steam、云存档、遥测。使用系统字体。音乐、图标、角色及地图为项目样片。
已知限制包括小窗口辅助字体偏小、演出与混音待优化。最低配置和真人时长待测。
反馈请附版本、步骤、预期与结果，分享存档或截图前请检查隐私。
Godot 4.8 及第三方声明见 Godot-LICENSES.txt。源码版本 {commit}。
''','utf-8-sig')
    info=dict(commit=commit,engine=engine,version=version,schema=1,content=1,
              files={p.name:dict(bytes=p.stat().st_size,sha256=digest(p)) for p in dest.iterdir()})
    (dest/'manifest.json').write_text(json.dumps(info,indent=2),'utf8')
    package=out/(name+'.zip')
    if package.exists(): raise FileExistsError(package)
    with zipfile.ZipFile(package,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
        for p in sorted(dest.iterdir()): z.write(p,name+'/'+p.name)
    if package.stat().st_size > 2_000_000_000: raise RuntimeError('包体超限')
    with zipfile.ZipFile(package) as z: z.extractall(out)
    for filename,entry in info['files'].items():
        if digest(out/name/filename)!=entry['sha256']: raise RuntimeError(filename)
    (out/(name+'.sha256')).write_text(digest(package)+'  '+package.name+'\n','ascii')
    print(package)

def archive_source(work,commit):
    path=work/'sources.zip'
    git('archive','--format=zip','--output='+str(path),commit,'--','scripts','scenes','data','project.godot','export_presets.cfg','icon.svg','icon.svg.import')
    return path

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('godot')
    parser.add_argument('--ref',default='HEAD')
    args=parser.parse_args()
    build(args.godot,args.ref)
