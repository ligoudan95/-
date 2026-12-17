"""独立回合制格子战斗数值模型，不是 Godot 玩法实现。仅使用 Python 标准库。"""
from __future__ import annotations
import argparse, copy, hashlib, json, math, random, statistics
from collections import Counter, deque
from dataclasses import dataclass, field
from pathlib import Path

ROOT=Path(__file__).resolve().parent
@dataclass
class Unit:
    uid:str
    role:str
    team:int
    pos:tuple
    hp:float
    maxhp:float
    defense:int
    speed:int
    move:int
    reach:int
    attack:int
    level:int=1
    mp:int=0
    maxmp:int=0
    ap:int=0
    turns:int=0
    moved:bool=False
    dead:bool=False
    facing:tuple=(-1,0)
    load:list=field(default_factory=list)
    used:set=field(default_factory=set)
    roundused:set=field(default_factory=set)
    states:dict=field(default_factory=dict)
    base_main_attribute:int=10
    main_attribute:int=10
    @property
    def alive(self):return self.hp>0 and not self.dead

class Battle:
    def __init__(self,cfg,seed=0,scenario='elite',party=None,level=3,branch='A',policy='skills',hp_scale=1.0,hit=None,carry=None,trace=False,layout='open',attribute_profile=None):
        self.cfg=cfg;self.rng=random.Random(seed);self.seed=seed;self.scenario=scenario;self.level=level
        self.attribute_profile=attribute_profile or cfg.get('default_attribute_profile','baseline')
        if self.attribute_profile not in cfg.get('attribute_growth_profiles',{}):raise ValueError(f'Unknown attribute profile: {self.attribute_profile}')
        self.branch=branch;self.policy=policy;self.hp_scale=hp_scale;self.hit=cfg['hit'] if hit is None else hit
        self.units=[];self.round=0;self.stage=1;self.boss_round=0;self.first=False;self.clock=0
        self.log=[];self.trace=trace;self.actions=Counter();self.metric=Counter();self.width=13;self.height=9
        self.walls={(6,y) for y in [0,1,3,5,7,8]} if layout=='corridor' else set()
        self.party=party or (['warrior','rogue','mage'] if scenario=='tutorial' else ['warrior','ranger','mage','priest'])
        points=max(0,level-1)
        for i,role in enumerate(self.party):
            d=cfg['roles'][role];con=d['attrs'][5]
            hp=level*(d['base_hp']+con)
            mp=d['mp']+(level-1)*d['mp_growth']
            nodes=[1]
            if level>=2:
                order=[2,4,3,5] if branch=='A' else [3,5,2,4]
                for node in order:
                    req=2 if node in (2,3) else 3
                    if len(nodes)-1<points and level>=req:nodes.append(node)
            if len(nodes)>4:nodes=nodes[1:]
            load=[s['id'] for s in cfg['skills'][role] if s['node'] in nodes]
            u=Unit(role,role,0,(1,1+i*2),hp,hp,d['defense'],d['speed'],d['move'],d['range'],cfg['normal_damage'],level,mp,mp,load=load,facing=(1,0))
            primary_index=d['primary_attribute_index'];u.base_main_attribute=d['attrs'][primary_index]
            profile=cfg['attribute_growth_profiles'][self.attribute_profile]
            gained=math.floor((level-1)*profile['increments_per_level'])
            u.main_attribute=u.base_main_attribute+gained
            if carry and role in carry:u.hp=min(hp,carry[role]['hp']);u.mp=min(mp,carry[role]['mp']);u.dead=u.hp<=0
            self.units.append(u)
        self.start_mp=sum(u.mp for u in self.units if u.team==0)
        if scenario=='tutorial':self.spawn('melee',2);self.spawn('ranged',1)
        elif scenario=='elite':self.spawn('elite',1);self.spawn('ranged',2);self.spawn('caster',1)
        elif scenario=='pre1':self.spawn('melee',2);self.spawn('ranged',2);self.spawn('caster',1)
        elif scenario=='pre2':self.spawn('elite_ranged',1);self.spawn('melee',2)
        elif scenario=='final':self.spawn('melee',4);self.spawn('ranged',2)
        elif scenario=='boss':self.stage=3;self.spawn('boss',1);self.boss_round=1
        else:raise ValueError(scenario)
    def note(self,text):
        if self.trace:self.log.append(f'第{self.round}轮 {text}')
    def spawn(self,role,count):
        data={'elite_ranged':(28,1,8,3,6,6),'melee':(16,1,6,3,1,4),'ranged':(12,0,8,3,5,4),'caster':(13,0,4,3,5,5),'elite':(34,2,7,3,1,6),'boss':(130,2,6,3,5,8)}
        for _ in range(count):
            hp,defense,speed,move,reach,atk=self.cfg.get('enemies',data)[role]
            if self.scenario=='tutorial' and self.cfg.get('tutorial_enemies'):
                hp,defense,speed,move,reach,atk=self.cfg['tutorial_enemies'][role]
            n=sum(u.team==1 for u in self.units)
            hp=round(hp*self.hp_scale)
            spots=[(x,y) for x in [10,11,9,12,8,7] for y in [1,3,5,7,0,2,4,6,8]]
            pos=next((p for p in spots if p not in self.walls and not self.occupied(p)),None)
            if pos is None:self.metric['spawn_blocked']+=1;continue
            u=Unit(f'e{n}',role,1,pos,hp,hp,defense,speed,move,reach,atk,self.level)
            self.units.append(u);self.note(f'{u.uid} {role}入场，生命{hp}，位置{pos}')
    def occupied(self,p):return any(u.alive and u.pos==p for u in self.units)
    @staticmethod
    def distance(a,b):return abs(a[0]-b[0])+abs(a[1]-b[1])
    def los(self,a,b):
        # 固定 Bresenham 墙体视线假设，不处理单位遮挡，贯穿另行检查友方。
        x,y=a;tx,ty=b;dx=abs(tx-x);sx=1 if x<tx else -1;dy=-abs(ty-y);sy=1 if y<ty else -1;err=dx+dy
        while (x,y)!=(tx,ty):
            e=2*err
            if e>=dy:err+=dy;x+=sx
            if e<=dx:err+=dx;y+=sy
            if (x,y) in self.walls:return False
        return True
    def canhit(self,u,t,r):return t.alive and self.distance(u.pos,t.pos)<=r and self.los(u.pos,t.pos)
    def reachable(self,u,budget):
        q=deque([u.pos]);path={u.pos:[]}
        while q:
            p=q.popleft()
            if len(path[p])>=budget:continue
            for dx,dy in [(0,-1),(1,0),(0,1),(-1,0)]:
                v=(p[0]+dx,p[1]+dy)
                if not(0<=v[0]<self.width and 0<=v[1]<self.height) or v in self.walls or v in path or self.occupied(v):continue
                path[v]=path[p]+[v];q.append(v)
        return path
    def getstate(self,u,key,source=None):
        vals=[(k,v) for k,v in u.states.items() if v['kind']==key and (source is None or v['source']==source)]
        return max(vals,key=lambda kv:kv[1]['value'],default=(None,None))
    def put(self,target,kind,source,value,extra=None):
        key=f'{kind}:{source.uid}'
        old=target.states.get(key)
        if kind in {'iron','bless','smokeshield'} and old:value=max(value,old['value'])
        if kind in {'mark','expose','judgmentmark'}:
            for other in self.units:
                if other is not target:other.states.pop(key,None)
        target.states[key]={'kind':kind,'source':source.uid,'expires':source.turns+1,'value':value,**(extra or {})}
    def scale(self,u,value):return value*(1+self.cfg['growth_per_level']*(u.level-1)) if u.team==0 else value
    def attribute_damage_multiplier(self,u):
        if u.team!=0:return 1.0
        return 1+self.cfg['primary_attribute_damage_per_point']*max(0,u.main_attribute-u.base_main_attribute)
    def effective_defense(self,u):return max(0,u.defense-(self.getstate(u,'shatter')[1] or {}).get('value',0))
    def shield_amount(self,u):return sum(v['value'] for v in u.states.values() if v['kind'] in {'iron','bless','smokeshield'})
    def heal(self,u,t,value):
        if not t.alive:return 0
        actual=min(t.maxhp-t.hp,round(self.scale(u,value)));t.hp+=actual;self.metric['healing']+=actual
        self.note(f'{u.uid}治疗{t.uid} {actual}，剩余生命{t.hp}');return actual
    def deal(self,u,t,base,extra=0,magic=False,consume=None):
        if not t.alive:return 0
        prob=self.hit if u.team==0 else self.cfg['enemy_hit']
        dx=t.pos[0]-u.pos[0];dy=t.pos[1]-u.pos[1]
        u.facing=((1 if dx>0 else -1),0) if abs(dx)>=abs(dy) and dx else (0,(1 if dy>0 else -1))
        if self.rng.random()>=prob:
            self.metric['miss']+=1;self.note(f'{u.uid}攻击{t.uid}未命中')
            return 0
        if u.team==0:
            for kind in ['mark','step','expose']:
                target=u if kind=='step' else t
                key,v=self.getstate(target,kind,u.uid if kind!='expose' else None)
                if v and (kind!='step' or self.distance(u.pos,t.pos)==1):extra+=v['value']
        defense=self.effective_defense(t)
        value=self.scale(u,base+extra)*self.attribute_damage_multiplier(u)
        _,penalty=self.getstate(u,'heavy')
        if penalty and u.turns==penalty['active']:value*=.75
        _,weak=self.getstate(u,'weak')
        if weak:value=max(0,value-weak['value'])
        value=max(1,math.floor(value-defense))
        if weak:
            u.states={k:v for k,v in u.states.items() if v['kind']!='weak'}
        absorbed=0
        for key,v in list(t.states.items()):
            if v['kind'] not in {'iron','bless','smokeshield'}:continue
            block=min(value,v['value']);value-=block;v['value']-=block;absorbed+=block
            if v['value']<=0:t.states.pop(key,None)
        self.metric['absorbed_'+str(t.team)]+=absorbed
        value=min(t.hp,value);t.hp-=value
        self.metric['damage_'+str(u.team)]+=value
        self.note(f'{u.uid}命中{t.uid} {value}，护盾吸收{absorbed}，剩余生命{t.hp}')
        if value>0 and u.team==0:
            for kind in ['mark','step','expose','judgmentmark']:
                target=u if kind=='step' else t
                key,v=self.getstate(target,kind,u.uid if kind in {'mark','step'} else None)
                if not v or (kind=='step' and self.distance(u.pos,t.pos)!=1):continue
                if kind=='judgmentmark':
                    priest=next(x for x in self.units if x.uid==v['source'])
                    receiver=u
                    if consume=='judgment' and v['source']==u.uid:
                        friends=[x for x in self.units if x.team==0 and x.alive and self.distance(u.pos,x.pos)<=4]
                        receiver=max(friends,key=lambda x:x.maxhp-x.hp,default=u)
                    self.heal(priest,receiver,v['value'])
                target.states.pop(key,None)
        if t.hp<=0:
            t.dead=True
            if t.team==0:self.metric['downs']+=1
            for other in self.units:
                other.states={k:v for k,v in other.states.items() if v['source']!=t.uid}
        return value
    def move(self,u,target,budget=None,retreat=False,free=False):
        slow=max((v['value'] for v in u.states.values() if v['kind'] in {'pin','frost'}),default=0)
        budget=max(0,u.move-slow) if budget is None else budget
        choices=self.reachable(u,budget)
        enemies=[x for x in self.units if x.team!=u.team and x.alive]
        def score(p):
            if retreat:return min((self.distance(p,e.pos) for e in enemies),default=0)
            d=self.distance(p,target.pos)
            return -max(0,d-u.reach)*10-(0 if self.los(p,target.pos) else 20)-len(choices[p])*.01
        dest=max(choices,key=score)
        if dest==u.pos:return False
        old=u.pos;path=choices[dest];u.pos=dest;u.moved=True
        if path:u.facing=(dest[0]-(path[-2][0] if len(path)>1 else old[0]),dest[1]-(path[-2][1] if len(path)>1 else old[1]))
        if not free:u.ap-=1;self.actions['move']+=1
        self.note(f'{u.uid}移动{old}→{dest}');return True
    def skill(self,u,s,t):
        sid=s['id'];u.ap-=s['ap'];u.mp-=s['mp'];u.roundused.add(sid)
        if s['once']:u.used.add(sid)
        self.actions[sid]+=1;self.note(f'{u.uid}施放{s["name"]}，AP剩{u.ap}，魔力剩{u.mp}')
        base=s['damage'];val=s['value']
        if sid=='heal':self.heal(u,t,val);return
        if sid in {'iron','bless'}:self.put(t,sid,u,round(self.scale(u,val)));return
        if sid=='prayer':
            for f in self.units:
                if f.alive and f.team==0 and self.distance(t.pos,f.pos)<=1:
                    bonus=3 if self.getstate(f,'bless',u.uid)[1] else 0;self.heal(u,f,val+bonus)
            return
        if sid in {'mark','expose','judgmentmark'}:self.put(t,sid,u,val);return
        if sid=='step':self.move(u,t,budget=2,free=True);self.put(u,'step',u,val);return
        if sid=='pierce':
            dx=0 if t.pos[0]==u.pos[0] else (1 if t.pos[0]>u.pos[0] else -1)
            dy=0 if t.pos[1]==u.pos[1] else (1 if t.pos[1]>u.pos[1] else -1)
            targets=[]
            for d in range(1,7):
                pos=(u.pos[0]+dx*d,u.pos[1]+dy*d)
                if pos in self.walls:break
                at=next((x for x in self.units if x.alive and x.pos==pos),None)
                if at and at.team==1:targets.append(at)
            for e in targets[:3]:self.deal(u,e,base)
            return
        if sid=='flame':
            for e in list(self.units):
                if e.alive and self.distance(e.pos,t.pos)<=1:
                    key,v=self.getstate(e,'ember',u.uid);n=self.deal(u,e,base,val if v else 0,True)
                    if n and v:e.states.pop(key,None)
            return
        extra=0;statekey=None
        if sid=='aim' and not u.moved:extra=val
        if sid=='backstab':
            behind=(t.pos[0]-t.facing[0],t.pos[1]-t.facing[1])
            if u.pos==behind:extra=val
        if sid=='shieldbash':statekey,v=self.getstate(u,'iron',u.uid);extra=val if v else 0
        if sid=='break':statekey,v=self.getstate(t,'shatter',u.uid);extra=val if v else 0
        if sid=='suppress':extra=val if self.getstate(t,'pin',u.uid)[1] else 0
        if sid=='ice':statekey,v=self.getstate(t,'frost',u.uid);extra=val if v else 0
        if sid=='judgment':extra=val if self.getstate(t,'judgmentmark',u.uid)[1] else 0
        hadexpose=bool(self.getstate(t,'expose',u.uid)[1])
        n=self.deal(u,t,base,extra,u.role in {'mage','priest'},sid)
        if n:
            if sid=='shieldbash' and statekey:u.states.pop(statekey,None)
            if sid in {'ice','break'} and statekey:t.states.pop(statekey,None)
            if sid=='shatter':self.put(t,'shatter',u,val)
            if sid in {'break','suppress'}:self.put(t,'weak',u,2)
            if sid=='pin':self.put(t,'pin',u,val)
            if sid=='frost':self.put(t,'frost',u,val)
            if sid=='ember':self.put(t,'ember',u,1)
        if sid=='heavy':self.put(u,'heavy',u,.75,{'active':u.turns+1})
        if sid=='smoke':
            self.move(u,t,budget=3,retreat=True,free=True);self.put(u,'smokeshield',u,round(self.scale(u,val)),{'start_expire':True})
        if sid=='opportunist' and n and hadexpose:self.move(u,t,budget=2,retreat=True,free=True)
    def candidates(self,u):
        enemies=[e for e in self.units if e.team!=u.team and e.alive]
        friends=[e for e in self.units if e.team==u.team and e.alive]
        opts=[]
        for t in enemies:
            if self.canhit(u,t,u.reach):
                d=max(1,self.scale(u,u.attack)*self.attribute_damage_multiplier(u)-self.effective_defense(t))
                opts.append((d*self.hit+ (3 if t.hp<=d else 0),'normal',t))
        if self.policy=='normal':return opts
        for s in self.cfg['skills'][u.role]:
            sid=s['id']
            if sid not in u.load or sid in u.roundused or sid in u.used or u.ap<s['ap'] or u.mp<s['mp']:continue
            targets=[u] if sid=='iron' else friends if sid in {'heal','bless','prayer'} else enemies
            for t in targets:
                if sid=='step':
                    if u.moved or self.getstate(u,'step',u.uid)[1] or self.distance(u.pos,t.pos)>4 or self.distance(u.pos,t.pos)<=1:continue
                    opts.append((3.2,s,t));continue
                if not self.canhit(u,t,s['range']):continue
                if sid in {'iron','bless'}:
                    threat=sum(self.distance(e.pos,t.pos)<=e.reach+e.move for e in enemies)
                    if self.shield_amount(t)>0 or threat==0:continue
                    score=min(self.scale(u,s['value']),threat*3)*.55/s['ap']
                elif sid=='heal':
                    missing=t.maxhp-t.hp
                    if missing<6:continue
                    score=min(missing,self.scale(u,s['value']))*.8/s['ap']+(2 if t.hp<t.maxhp*.3 else 0)
                elif sid=='prayer':
                    score=sum(min(f.maxhp-f.hp,self.scale(u,s['value']+(3 if self.getstate(f,'bless',u.uid)[1] else 0))) for f in friends if self.distance(t.pos,f.pos)<=1)*.8/s['ap']
                    if score<3:continue
                elif sid in {'mark','expose','judgmentmark'}:
                    if self.getstate(t,sid,u.uid)[1]:continue
                    # 计算实际后续行动机会，避免每回合无意义重挂标记。
                    if sid=='mark':score=self.scale(u,s['value'])*self.hit/(1+s['ap'])
                    elif sid=='expose':score=self.scale(u,s['value'])*self.hit*.75/s['ap']
                    else:
                        missing=max((f.maxhp-f.hp for f in friends),default=0)
                        if missing<4:continue
                        score=min(missing,self.scale(u,s['value']))*.65/s['ap']
                    if u.ap>s['ap']+1:score+=1
                    if self.policy=='combo' and t.hp>10 and u.ap>=3:score+=3
                else:
                    extra=0;support=0;count=1
                    if sid=='aim' and not u.moved:extra=s['value']
                    if sid=='shieldbash' and self.getstate(u,'iron',u.uid)[1]:extra=s['value']
                    if sid=='shatter' and t.hp>8:support=2 if self.policy!='combo' else 5
                    if sid=='break' and self.getstate(t,'shatter',u.uid)[1]:extra=s['value']
                    if sid=='suppress' and self.getstate(t,'pin',u.uid)[1]:extra=s['value'];support=1
                    if sid=='pin':support=1
                    if sid=='frost':support=1 if self.policy!='combo' else 4
                    if sid=='ice' and self.getstate(t,'frost',u.uid)[1]:extra=s['value']
                    if sid=='ember' and 'flame' in u.load and 'flame' not in u.used:support=2 if self.policy!='combo' else 5
                    if sid=='judgment' and self.getstate(t,'judgmentmark',u.uid)[1]:extra=s['value'];support=2
                    if sid=='smoke' and u.hp<u.maxhp*.7:support=3
                    if sid=='opportunist' and self.getstate(t,'expose',u.uid)[1]:support=2
                    if sid=='pierce':
                        if t.pos[0]!=u.pos[0] and t.pos[1]!=u.pos[1]:continue
                        dx=0 if t.pos[0]==u.pos[0] else (1 if t.pos[0]>u.pos[0] else -1);dy=0 if t.pos[1]==u.pos[1] else (1 if t.pos[1]>u.pos[1] else -1)
                        ray=[]
                        for d in range(1,7):
                            pos=(u.pos[0]+dx*d,u.pos[1]+dy*d)
                            if pos in self.walls:break
                            ray.extend(e for e in self.units if e.alive and e.pos==pos)
                        if any(e.team==0 for e in ray):continue
                        count=min(3,len(ray))
                    if sid=='flame':
                        if any(f.team==0 and f.alive and self.distance(f.pos,t.pos)<=1 for f in self.units):continue
                        count=sum(self.distance(e.pos,t.pos)<=1 for e in enemies)
                        if self.getstate(t,'ember',u.uid)[1]:extra=s['value']
                    damage=max(1,self.scale(u,s['damage']+extra)*self.attribute_damage_multiplier(u)-self.effective_defense(t))
                    score=(min(t.hp,damage)*self.hit*count+support)/s['ap']
                    if sid=='heavy':score-=.8
                    if t.hp<=damage:score+=2
                    # 法系按可用魔力留出后续战斗预算，不是最优策略。
                    score-=s['mp']*.025
                opts.append((score,s,t))
        return opts
    def turn(self,u):
        u.turns+=1;u.ap=self.cfg['ap'] if u.team==0 or u.role=='boss' else self.cfg.get('enemy_ap',3);u.moved=False;u.roundused.clear()
        u.states={k:v for k,v in u.states.items() if not(v.get('start_expire') and v['expires']<=u.turns)}
        loops=0
        while u.ap>0 and u.alive and loops<12:
            loops+=1;enemies=[e for e in self.units if e.team!=u.team and e.alive]
            if not enemies:break
            if u.team==1:
                targets=[e for e in enemies if self.canhit(u,e,u.reach)]
                if targets:
                    # 同等射程优先受伤目标，仍受路径与视线限制。
                    t=min(targets,key=lambda e:(e.hp/e.maxhp,self.distance(u.pos,e.pos),e.uid))
                    u.ap-=1;self.actions['enemy_attack']+=1
                    self.deal(u,t,u.attack)
                else:
                    t=min(enemies,key=lambda e:self.distance(u.pos,e.pos))
                    if not self.move(u,t):break
            else:
                opts=self.candidates(u)
                if opts:
                    _,s,t=max(opts,key=lambda o:o[0])
                    if s=='normal':u.ap-=1;self.actions['normal']+=1;self.deal(u,t,u.attack)
                    else:self.skill(u,s,t)
                else:
                    t=min(enemies,key=lambda e:self.distance(u.pos,e.pos))
                    if not self.move(u,t):break
            boss=[x for x in self.units if x.role=='boss']
            if boss and not boss[0].alive:return
        for t in self.units:
            t.states={k:v for k,v in t.states.items() if not(v['source']==u.uid and v['expires']<=u.turns)}
        # 下一次伤害削弱在首个命中的直接攻击结算时消费。
    def run(self,limit=25):
        outcome='timeout'
        for r in range(1,limit+1):
            self.round=r
            self.note('轮首队伍 '+str({u.uid:(round(u.hp),u.mp,u.pos) for u in self.units if u.team==0}))
            friends=[u for u in self.units if u.team==0 and u.alive]
            enemies=[u for u in self.units if u.team==1 and u.alive]
            if not friends:outcome='loss';break
            if self.scenario=='final' and self.stage<3:
                if not enemies or (self.stage==1 and r>=3) or (self.stage==2 and r>=6):
                    self.stage+=1
                    if self.stage==2:self.spawn('elite',1);self.spawn('ranged',2)
                    else:self.spawn('boss',1);self.boss_round=r
            queue=sorted([u for u in self.units if u.alive],key=lambda u:(-u.speed,u.uid))
            for u in queue:
                if not u.alive:continue
                self.turn(u)
                boss=[x for x in self.units if x.role=='boss']
                if boss and not boss[0].alive:outcome='win';break
                if not any(x.team==0 and x.alive for x in self.units):outcome='loss';break
                if not any(x.team==1 and x.alive for x in self.units) and self.scenario!='final':outcome='win';break
            if outcome!='timeout':break
            if self.stage==3:
                boss=next((u for u in self.units if u.role=='boss' and u.alive),None)
                if boss:
                    self.clock+=1
                    due=(r-self.boss_round+1>=3) if not self.first else self.clock>=(2 if boss.hp<boss.maxhp*.5 else 3)
                    if due:self.spawn('melee',3 if boss.hp<boss.maxhp*.5 else 2);self.first=True;self.clock=0;self.metric['summons']+=1
        return {'seed':self.seed,'outcome':outcome,'rounds':self.round,'downs':self.metric['downs'],
                'hp_remaining':round(sum(max(0,u.hp) for u in self.units if u.team==0)),
                'hp_total':round(sum(u.maxhp for u in self.units if u.team==0)),
                'mp_spent':self.start_mp-sum(u.mp for u in self.units if u.team==0),
                'metrics':dict(self.metric),'actions':dict(self.actions),
                'party_state':{u.role:{'hp':u.hp,'mp':u.mp,'main_attribute':u.main_attribute,'base_main_attribute':u.base_main_attribute} for u in self.units if u.team==0},'log':self.log}

def summary(rows):
    return {'n':len(rows),'wins':sum(r['outcome']=='win' for r in rows),'win_rate':round(sum(r['outcome']=='win' for r in rows)/len(rows),3),
            'rounds_mean':round(statistics.mean(r['rounds'] for r in rows),2),
            'rounds_p90':sorted(r['rounds'] for r in rows)[min(len(rows)-1,math.ceil(.9*len(rows))-1)],
            'downs_mean':round(statistics.mean(r['downs'] for r in rows),2),
            'hp_pct_mean':round(statistics.mean(r['hp_remaining']/r['hp_total'] for r in rows)*100,1),
            'mp_spent_mean':round(statistics.mean(r['mp_spent'] for r in rows),1),
            'summons_mean':round(statistics.mean(r['metrics'].get('summons',0) for r in rows),2),
            'actions':dict(sum((Counter(r['actions']) for r in rows),Counter()))}

def selftest(cfg):
    # 使用模型夹具验证规则实现，不代表设计本身已经定稿。
    b=Battle(cfg,trace=True);u=b.units[0];t=next(x for x in b.units if x.team==1)
    assert all(sum(x['attrs'])==48 for x in cfg['roles'].values())
    for role,ss in cfg['skills'].items():assert [s['node'] for s in ss]==[1,2,3,4,5]
    for lv in [1,2,3,4,5]:
        test=Battle(cfg,level=lv)
        assert all(len(x.load)<=4 for x in test.units if x.team==0)
        assert all(s['required_level']<=lv for x in test.units if x.team==0 for s in cfg['skills'][x.role] if s['id'] in x.load)
    b.put(u,'iron',u,8);b.put(u,'iron',u,8);assert b.shield_amount(u)==8
    b.hit=1;t.pos=(2,1);u.pos=(1,1);before=t.hp;b.deal(u,t,10);assert t.hp<before
    t.hp=1;b.deal(u,t,100);assert t.hp==0 and t.dead
    assert Battle(cfg,seed=41).run()==Battle(cfg,seed=41).run()
    return ['属性总和','五节点编号','等级和四槽约束','同源护盾不叠加','合法伤害','生命下限','相同种子可复现']

def main():
    pa=argparse.ArgumentParser();pa.add_argument('--config',default='parameters-v2.json');pa.add_argument('--samples',type=int,default=200);pa.add_argument('--out',default='results-v2.json');pa.add_argument('--profile',default=None);args=pa.parse_args()
    cfg=json.loads((ROOT/args.config).read_text(encoding='utf-8'));tests=selftest(cfg)
    if args.profile:cfg['default_attribute_profile']=args.profile
    cases=[]
    for scenario,lv in [('tutorial',1),('elite',3),('pre1',3),('pre2',3),('final',3),('final',5)]:
        for branch in ['A','B']:
            for policy in ['normal','skills','combo']:
                cases.append(dict(scenario=scenario,level=lv,branch=branch,policy=policy))
    for party in [['warrior','rogue','mage','priest'],['warrior','ranger','rogue','mage'],['warrior','ranger','rogue','priest'],['warrior']]:
        cases.append(dict(scenario='final',level=3,branch='B',policy='skills',party=party))
    for party in [['ranger','rogue','mage','priest']]:
        cases.append(dict(scenario='final',level=3,branch='A',policy='skills',party=party))
    for hit in [.7,.95]:cases.append(dict(scenario='final',level=3,branch='A',policy='skills',hit=hit))
    for scale in [.8,1.2]:cases.append(dict(scenario='final',level=3,branch='A',policy='skills',hp_scale=scale))
    cases.append(dict(scenario='final',level=3,branch='A',policy='skills',layout='corridor'))
    results=[];raw=[]
    for case in cases:
        rows=[Battle(cfg,seed=cfg['seed_start']+i,**case).run() for i in range(args.samples)]
        results.append({'case':case,**summary(rows)});raw.append({'case':case,'rows':rows})
    chain=[]
    for i in range(args.samples):
        state=None;entries=[]
        for idx,scenario in enumerate(['pre1','pre2','final']):
            b=Battle(cfg,seed=cfg['seed_start']+i*3+idx,scenario=scenario,level=3,carry=state)
            row=b.run();entries.append(row)
            if row['outcome']!='win':break
            state=row['party_state']
        chain.append({'complete':len(entries)==3 and entries[-1]['outcome']=='win','entries':entries})
    sample=Battle(cfg,seed=cfg['seed_start'],scenario='final',level=3,branch='B',policy='combo',trace=True).run()
    sensitivity=[]
    for key,value in [('ap',2),('ap',4),('enemy_ap',3),('mp_scale',.75)]:
        alt=copy.deepcopy(cfg)
        if key=='mp_scale':
            for role in alt['roles'].values():
                role['mp']=round(role['mp']*value);role['mp_growth']=round(role['mp_growth']*value)
        else:alt[key]=value
        rows=[Battle(alt,seed=cfg['seed_start']+i,scenario='final',level=3,branch='B',policy='combo').run() for i in range(args.samples)]
        sensitivity.append({'changed':{key:value},**summary(rows)})
    profile_results={}
    for profile_name in cfg['attribute_growth_profiles']:
        rows=[Battle(cfg,seed=cfg['seed_start']+i,scenario='final',level=lv,branch='A',policy='skills',party=['warrior','ranger','mage','priest'],attribute_profile=profile_name).run() for lv in [3,5] for i in range(args.samples)]
        profile_results[profile_name]={str(lv):summary(rows[j*args.samples:(j+1)*args.samples]) for j,lv in enumerate([3,5])}
    data={'model_version':'numeric-v2-primary-damage','config':args.config,'config_sha256':hashlib.sha256((ROOT/args.config).read_bytes()).hexdigest(),'default_attribute_profile':cfg['default_attribute_profile'],'attribute_profiles':cfg['attribute_growth_profiles'],'profile_comparison':profile_results,'tests':tests,'samples_per_case':args.samples,'results':results,
          'chain':{'n':args.samples,'completed':sum(r['complete'] for r in chain),'rows':chain},'sensitivity':sensitivity,'sample_battle':sample,'raw':raw}
    (ROOT/args.out).write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf-8')
    for r in results:print(json.dumps({k:v for k,v in r.items() if k!='actions'},ensure_ascii=False))
    for x in sensitivity:print('sensitivity',json.dumps({k:v for k,v in x.items() if k!='actions'},ensure_ascii=False))
    print('chain',sum(r['complete'] for r in chain),'/',len(chain));print('selftest',len(tests))
if __name__=='__main__':main()
