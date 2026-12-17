"""固定夹具下的十流派收益比较，非全局最优搜索。"""
import copy,json
from pathlib import Path
from simulate import Battle,Unit
ROOT=Path(__file__).resolve().parent
CFG=json.loads((ROOT/'parameters-v2.json').read_text(encoding='utf-8'))
PAIRS={'warrior':[['iron','shieldbash'],['shatter','break']],
       'ranger':[['mark','pierce'],['pin','suppress']],
       'rogue':[['step','smoke'],['expose','opportunist']],
       'mage':[['frost','ice'],['ember','flame']],
       'priest':[['bless','prayer'],['judgmentmark','judgment']]}

def setup(role):
    b=Battle(copy.deepcopy(CFG),seed=16000,scenario='boss',party=[role],level=3,hit=1,trace=True)
    u=b.units[0];e=b.units[1];u.pos=(4,4);u.turns=1;u.ap=3;u.mp=u.maxmp=1000
    e.pos=(5,4);e.hp=e.maxhp=1000;e.defense=2;e.facing=(-1,0)
    u.hp=u.maxhp-30
    return b,u,e

def run(role,pair):
    b,u,e=setup(role);spentap=0;spentmp=0
    if pair[0]=='step':u.pos=(2,4)
    if pair[1]=='prayer':
        for i,pos in enumerate([(4,3),(4,5)]):
            b.units.append(Unit(f'ally{i}','warrior',0,pos,20,60,1,7,3,1,4,3))
    if role=='mage':u.pos=(2,4)
    startenemy=sum(x.hp for x in b.units if x.team==1);starthp=sum(x.hp for x in b.units if x.team==0)
    for sid in pair:
        s=next(x for x in CFG['skills'][role] if x['id']==sid)
        if u.ap<s['ap']:
            u.turns+=1;u.ap=3;u.roundused.clear();u.moved=False
        assert u.ap>=s['ap'] and u.mp>=s['mp']
        target=u if sid in {'iron','bless','prayer'} else e
        b.skill(u,s,target);spentap+=s['ap'];spentmp+=s['mp']
    return {'role':role,'pair':pair,'ap':spentap,'mp':spentmp,'own_turns':u.turns,
            'damage':round(startenemy-sum(x.hp for x in b.units if x.team==1)),
            'healing':round(sum(x.hp for x in b.units if x.team==0)-starthp),
            'shield_remaining':round(b.shield_amount(u)),
            'target_defense_after':b.effective_defense(e),'end_pos':u.pos,'trace':b.log}

def special():
    result={}
    b,u,e=setup('ranger');u.pos=(4,4);e.pos=(5,4)
    for i,x in enumerate([6,7]):b.units.append(Unit(f'aoe{i}','melee',1,(x,4),100,100,2,6,3,1,4,3))
    b.skill(u,next(s for s in CFG['skills']['ranger'] if s['id']=='mark'),e)
    u.ap=3;b.skill(u,next(s for s in CFG['skills']['ranger'] if s['id']=='pierce'),e)
    result['pierce_three_targets_damage']=b.metric['damage_0']
    b,u,e=setup('mage')
    for i,pos in enumerate([(5,3),(6,4)]):b.units.append(Unit(f'fire{i}','melee',1,pos,100,100,2,6,3,1,4,3))
    b.skill(u,next(s for s in CFG['skills']['mage'] if s['id']=='ember'),e)
    # 保留正前方近战队友在范围内，检查友军损失。
    friend=Unit('friend','warrior',0,(5,5),60,60,2,7,3,1,4,3);b.units.append(friend)
    u.turns=2;u.ap=3;b.skill(u,next(s for s in CFG['skills']['mage'] if s['id']=='flame'),e)
    result['ember_flame_three_enemies_damage']=round(sum(100-x.hp for x in b.units if x.uid.startswith('fire'))+1000-e.hp)
    result['flame_friendly_loss']=60-friend.hp
    # 施法者同在四邻接范围，自身也会受伤。
    result['flame_caster_loss']=u.maxhp-30-u.hp
    return result

if __name__=='__main__':
    rows=[run(role,pair) for role,pairs in PAIRS.items() for pair in pairs]
    out={'level':3,'hit':1,'enemy_defense':2,'description':'组合夹具为累计AP消耗，超过3AP时跨自身回合，无敌方行动。结果不能替代整场战斗。','pairs':rows,'special':special()}
    (ROOT/'skill-probes-v2.json').write_text(json.dumps(out,ensure_ascii=False,indent=2),encoding='utf-8')
    for row in rows:print({k:v for k,v in row.items() if k!='trace'})
    print(out['special'])
