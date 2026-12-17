"""数值模型回归测试，不代表 Godot 功能验收。"""
import copy, json, unittest
from pathlib import Path
from simulate import Battle, Unit
ROOT=Path(__file__).resolve().parent
CFG=json.loads((ROOT/'parameters-v2.json').read_text(encoding='utf-8'))
class ModelTests(unittest.TestCase):
    def battle(self,role='warrior',level=3):
        b=Battle(copy.deepcopy(CFG),seed=3,scenario='boss',party=[role],level=level,hit=1)
        u=b.units[0];e=b.units[1];u.pos=(4,4);e.pos=(5,4);e.hp=e.maxhp=1000
        u.mp=u.maxmp=1000;u.ap=20
        return b,u,e
    def find(self,role,sid):return next(s for s in CFG['skills'][role] if s['id']==sid)
    def test_all_25_skills_execute(self):
        for role,skills in CFG['skills'].items():
            for s in skills:
                with self.subTest(skill=s['id']):
                    b,u,e=self.battle(role)
                    u.hp=u.maxhp/2
                    t=u if s['id'] in {'iron','bless','heal','prayer'} else e
                    a,m=u.ap,u.mp;b.skill(u,s,t)
                    self.assertEqual(u.ap,a-s['ap']);self.assertEqual(u.mp,m-s['mp'])
                    self.assertEqual(b.actions[s['id']],1)
                    self.assertTrue(e.hp>=0 and u.hp<=u.maxhp)
                    if s['once']:self.assertIn(s['id'],u.used)
    def test_iron_shieldbash(self):
        b,u,e=self.battle();b.skill(u,self.find('warrior','iron'),u)
        self.assertGreater(b.shield_amount(u),0)
        b.skill(u,self.find('warrior','shieldbash'),e)
        self.assertEqual(b.shield_amount(u),0)
        self.assertEqual(e.maxhp-e.hp,14) # floor((7+4)*1.4*1.05-2)，三级期望成长主属性+1
    def test_shatter_break(self):
        b,u,e=self.battle();b.skill(u,self.find('warrior','shatter'),e)
        self.assertEqual(b.effective_defense(e),0)
        b.skill(u,self.find('warrior','break'),e)
        self.assertIsNone(b.getstate(e,'shatter',u.uid)[1]);self.assertIsNotNone(b.getstate(e,'weak')[1])
    def test_mark_only_owner(self):
        b,u,e=self.battle('ranger');b.put(e,'mark',u,4)
        f=Unit('friend','warrior',0,(5,5),50,50,1,7,3,1,4,3);b.units.append(f)
        b.deal(f,e,5)
        self.assertIsNotNone(b.getstate(e,'mark',u.uid)[1])
        b.deal(u,e,5);self.assertIsNone(b.getstate(e,'mark',u.uid)[1])
    def test_frost_ice_consumption(self):
        b,u,e=self.battle('mage');b.skill(u,self.find('mage','frost'),e)
        self.assertIsNotNone(b.getstate(e,'frost',u.uid)[1])
        b.skill(u,self.find('mage','ice'),e);self.assertIsNone(b.getstate(e,'frost',u.uid)[1])
    def test_fire_aoe_and_friendly_fire(self):
        b,u,e=self.battle('mage');b.put(e,'ember',u,1)
        f=Unit('friend','warrior',0,(5,5),50,50,1,7,3,1,4,3);b.units.append(f)
        b.skill(u,self.find('mage','flame'),e)
        self.assertLess(f.hp,f.maxhp);self.assertIsNone(b.getstate(e,'ember',u.uid)[1])
    def test_heal_cap_and_no_revive(self):
        b,u,e=self.battle('priest');u.hp=u.maxhp-1;b.heal(u,u,100);self.assertEqual(u.hp,u.maxhp)
        u.hp=0;u.dead=True;b.heal(u,u,100);self.assertEqual(u.hp,0) # 模型未模拟急救与濒死，不伪造复活验证。
    def test_judgment_once_heal(self):
        b,u,e=self.battle('priest');u.hp=u.maxhp-20
        b.put(e,'judgmentmark',u,5);before=u.hp
        b.skill(u,self.find('priest','judgment'),e)
        self.assertEqual(u.hp-before,7);self.assertIsNone(b.getstate(e,'judgmentmark',u.uid)[1])
    def test_miss_keeps_mark(self):
        b,u,e=self.battle('ranger');b.hit=0;b.put(e,'mark',u,4);before=e.hp
        b.deal(u,e,10);self.assertEqual(e.hp,before);self.assertIsNotNone(b.getstate(e,'mark',u.uid)[1])
    def test_expiry_at_source_next_turn_end(self):
        b,u,e=self.battle('warrior');u.turns=1;b.put(u,'iron',u,8)
        u.pos=(0,0);e.pos=(12,8);b.turn(u)
        self.assertIsNone(b.getstate(u,'iron',u.uid)[1])
    def test_ap_and_mp_reject_from_candidates(self):
        b,u,e=self.battle('mage');u.load=[s['id'] for s in CFG['skills']['mage']];u.mp=0;u.ap=1
        self.assertFalse(any(isinstance(s,dict) for _,s,_ in b.candidates(u)))
    def test_normal_is_not_once_per_turn(self):
        b,u,e=self.battle();b.policy='normal';b.turn(u);self.assertEqual(b.actions['normal'],3)
    def test_damage_weak_consumed_once(self):
        b,u,e=self.battle();b.put(u,'weak',e,2);b.deal(u,e,10)
        self.assertIsNone(b.getstate(u,'weak')[1])
    def test_reproducible(self):self.assertEqual(Battle(CFG,seed=9).run(),Battle(CFG,seed=9).run())
    def test_movement_no_overlap_or_wall(self):
        b,u,e=self.battle();b.walls.add((4,3));reachable=b.reachable(u,4)
        self.assertNotIn((4,3),reachable);self.assertNotIn(e.pos,reachable)
    def test_boss_summon_clock(self):
        cfg=copy.deepcopy(CFG);cfg['normal_damage']=0
        b=Battle(cfg,scenario='boss',party=['warrior'],level=5,policy='normal',trace=True)
        b.units[1].hp=b.units[1].maxhp=100000
        b.units[0].hp=b.units[0].maxhp=100000
        b.run(limit=6)
        self.assertEqual(b.metric['summons'],2)
        self.assertTrue(any('第3轮' in x and 'melee入场' in x for x in b.log))
        self.assertTrue(any('第6轮' in x and 'melee入场' in x for x in b.log))
    def test_primary_attribute_damage_multiplier(self):
        cfg=copy.deepcopy(CFG)
        baseline=Battle(cfg,level=3,party=['warrior'],attribute_profile='baseline',hit=1)
        expected=Battle(cfg,level=3,party=['warrior'],attribute_profile='expected',hit=1)
        high=Battle(cfg,level=3,party=['warrior'],attribute_profile='high',hit=1)
        ub,ue,uh=baseline.units[0],expected.units[0],high.units[0]
        self.assertEqual((ub.base_main_attribute,ub.main_attribute),(12,12))
        self.assertEqual((ue.base_main_attribute,ue.main_attribute),(12,13))
        self.assertEqual((uh.base_main_attribute,uh.main_attribute),(12,14))
        self.assertAlmostEqual(baseline.attribute_damage_multiplier(ub),1.0)
        self.assertAlmostEqual(expected.attribute_damage_multiplier(ue),1.05)
        self.assertAlmostEqual(high.attribute_damage_multiplier(uh),1.10)
        target=baseline.units[1];target.pos=(5,4);ub.pos=(4,4);target.hp=target.maxhp=1000;target.defense=0
        target2=expected.units[1];target2.pos=(5,4);ue.pos=(4,4);target2.hp=target2.maxhp=1000;target2.defense=0
        baseline.deal(ub,target,20);expected.deal(ue,target2,20)
        self.assertEqual(1000-target.hp,28)
        self.assertEqual(1000-target2.hp,29)
    def test_all_five_roles_use_their_primary_attribute(self):
        indexes={'warrior':0,'ranger':1,'rogue':2,'mage':3,'priest':4}
        for role,index in indexes.items():
            with self.subTest(role=role):
                b=Battle(copy.deepcopy(CFG),level=3,party=[role],attribute_profile='expected')
                u=b.units[0]
                self.assertEqual(u.base_main_attribute,CFG['roles'][role]['attrs'][index])
                self.assertEqual(u.main_attribute,u.base_main_attribute+1)
                self.assertAlmostEqual(b.attribute_damage_multiplier(u),1.05)
    def test_attribute_baseline_is_not_penalized(self):
        b,u,e=self.battle();u.base_main_attribute=12;u.main_attribute=10
        self.assertEqual(b.attribute_damage_multiplier(u),1.0)
    def test_node_gates_and_four_slots(self):
        for lv in range(1,6):
            for branch in ['A','B']:
                b=Battle(CFG,level=lv,party=list(CFG['roles']),branch=branch)
                for u in b.units:
                    if u.team:continue
                    self.assertLessEqual(len(u.load),4)
                    for s in CFG['skills'][u.role]:
                        if s['id'] in u.load:self.assertLessEqual(s['required_level'],lv)
if __name__=='__main__':unittest.main(verbosity=2)
