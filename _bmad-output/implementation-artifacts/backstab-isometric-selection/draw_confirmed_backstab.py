"""按用户指定编号绘制2:1菱形格背刺范围，左234、右678。"""
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
ROOT=Path(__file__).resolve().parents[3]
OUT=ROOT/'_bmad-output/planning-artifacts/demo档案/01-玩法系统/backstab-isometric-confirmed.png'
NUMBERS={(0,0):1,(1,0):2,(2,0):3,(2,1):4,(2,2):5,(1,2):6,(0,2):7,(0,1):8}
REAR={'left':{2,3,4},'right':{6,7,8}}
TW,TH=220,110
EDGE_NEIGHBORS={2,4,6,8}
def rear_offsets(facing):
    return {(c-1,r-1) for (c,r),number in NUMBERS.items() if number in REAR[facing]}
def legal_backstab_numbers(facing):
    return EDGE_NEIGHBORS | REAR[facing]
def validate_positions():
    assert rear_offsets('left')=={(0,-1),(1,-1),(1,0)}
    assert rear_offsets('right')=={(0,1),(-1,1),(-1,0)}
    assert legal_backstab_numbers('left')=={2,3,4,6,8}
    assert legal_backstab_numbers('right')=={2,4,6,7,8}
    for facing in REAR:
        assert len(legal_backstab_numbers(facing))==5
        assert len(REAR[facing]-EDGE_NEIGHBORS)==1


def center(c,r,ox,oy):return ox+(c-r)*TW//2,oy+(c+r-2)*TH//2

def main():
    validate_positions()
    assert TW==TH*2
    assert set(NUMBERS.values())==set(range(1,9))
    assert REAR['left']=={2,3,4} and REAR['right']=={6,7,8}
    assert {(2-c,2-r) for c,r in NUMBERS if NUMBERS[c,r] in REAR['left']}=={(c,r) for c,r in NUMBERS if NUMBERS[c,r] in REAR['right']}
    W,H,S=1680,900,2
    im=Image.new('RGB',(W*S,H*S),'#111a27');d=ImageDraw.Draw(im)
    def font(n,b=False):return ImageFont.truetype('C:/Windows/Fonts/msyhbd.ttc' if b else 'C:/Windows/Fonts/msyh.ttc',n*S)
    def text(x,y,t,n=24,color='#e9f1fc',b=False,anchor=None):d.text((x*S,y*S),t,font=font(n,b),fill=color,anchor=anchor)
    def poly(points,color,outline='#8aa6c2',width=2):
        q=[(x*S,y*S) for x,y in points];d.polygon(q,fill=color);d.line(q+[q[0]],fill=outline,width=width*S,joint='curve')
    text(60,32,'菱形地格背刺范围 · 按指定编号',37,b=True)
    text(60,94,'单格宽高 2∶1　沿用原图编号　绿色为背刺加伤格　目标仅区分朝左与朝右',23,color='#b4c4d8')
    for facing,ox in [('left',440),('right',1240)]:
        oy=450;left=facing=='left'
        text(ox,179,'目标朝左' if left else '目标朝右',31,b=True,anchor='mm')
        text(ox,223,'背刺格  2、3、4' if left else '背刺格  6、7、8',25,color='#83e6af',b=True,anchor='mm')
        for c,r in sorted([(c,r) for c in range(3) for r in range(3)],key=lambda q:sum(q)):
            x,y=center(c,r,ox,oy);num=NUMBERS.get((c,r));selected=num in REAR[facing]
            color='#14583f' if selected else '#2b4059'
            border='#78e2a4' if selected else '#8aa6c2'
            if (c,r)==(1,1):color='#84523a';border='#f2be83'
            poly([(x,y-TH//2),(x+TW//2,y),(x,y+TH//2),(x-TW//2,y)],color,border,3 if selected else 2)
            if num is not None:text(x,y,str(num),31,b=True,anchor='mm')
        # 侧面角色轮廓，鼻尖与外侧箭头同时表达屏幕左右朝向。
        sign=-1 if left else 1
        d.ellipse(((ox-16)*S,(oy-43)*S,(ox+16)*S,(oy-11)*S),fill='#f3d5ac')
        poly([(ox+sign*12,oy-36),(ox+sign*26,oy-26),(ox+sign*12,oy-22)],'#f3d5ac','#f3d5ac',1)
        d.rounded_rectangle(((ox-20)*S,(oy-6)*S,(ox+20)*S,(oy+25)*S),radius=7*S,fill='#edb769')
        for dx in [-11,11]:d.line(((ox+dx)*S,(oy+20)*S,(ox+dx)*S,(oy+37)*S),fill='#edb769',width=8*S)
        start=ox+sign*42;end=ox+sign*84;ay=oy-7
        d.line((start*S,ay*S,end*S,ay*S),fill='#ffe0a6',width=4*S)
        poly([(end,ay),(end-sign*12,ay-8),(end-sign*12,ay+8)],'#ffe0a6','#ffe0a6',1)
        text(ox,674,'右上 → 正右 → 右下' if left else '左下 → 正左 → 左上',23,color='#a5edc4',anchor='mm')
    d.rounded_rectangle((65*S,754*S,100*S,789*S),radius=5*S,fill='#14583f',outline='#78e2a4',width=2*S)
    text(119,754,'绿色三格获得背刺加伤，其他编号格不获得背刺加伤。',25)
    text(65,816,'图中方向均指屏幕方向。正上方1、正下方5均不属于这两种朝向的背刺加伤格。',23,color='#b4c4d8')
    im.resize((W,H),Image.Resampling.LANCZOS).save(OUT)
    print(OUT);print('编号与镜像检查通过，朝左234、朝右678。')
if __name__=='__main__':main()
