"""Scheduled prompts and trial comparison. Cue time is not physical input time."""
from collections import defaultdict
import math

TARGETS = ('XButton1', 'XButton2', *(f'F{i}' for i in range(13,25)), 'BrowserBack', 'BrowserForward', 'BrowserHome')


def build_guide(kind, target):
    if kind not in ('single','hold','double') or target not in TARGETS:
        raise ValueError('ガイドの操作・対象入力が不正です。')
    count, stride, offsets = {
        'single': (20, 2500, [(0,'down'),(350,'up')]),
        'hold': (5, 6500, [(0,'down'),(4000,'up')]),
        'double': (10, 3500, [(0,'down'),(120,'up'),(300,'down'),(420,'up')]),
    }[kind]
    trials, cues = [], []
    for i in range(count):
        start=2000+i*stride
        trial=dict(id=i+1, start_ms=start-600, end_ms=start+offsets[-1][0]+1000,
                   expected_down=2 if kind=='double' else 1, expected_up=2 if kind=='double' else 1,
                   down_ms=start, up_ms=start+offsets[-1][0])
        trials.append(trial)
        for offset, action in offsets:
            cues.append(dict(id=len(cues)+1, trial=i+1, t_ms=start+offset, action=action))
    return dict(version=1, kind=kind, target=target, trials=trials, cues=cues,
                duration_ms=trials[-1]['end_ms']+1000,
                timing_note='合図は操作区間の目安です。表示・音声・人の反応には遅れがあり、物理押下時刻ではありません。')


def guide_report(details, metadata, end_ms):
    original=metadata.get('guide')
    if not isinstance(original,dict):return None
    plan=build_guide(original.get('kind'),original.get('target'))
    groups=defaultdict(list)
    for e in details:
        if e['control']==plan['target'] and e['action'] in ('down','up') and e.get('reason')!='キーリピート':
            groups[(e['stream'],e['device'])].append(e)
    if not groups:groups[('none','none')]=[]
    presentations={p['cue_id']:p for p in metadata.get('guide_presentations',[]) if isinstance(p,dict) and type(p.get('cue_id')) is int}
    reviews=metadata.get('guide_reviews',{})
    rows=[]
    for (source,device),events in groups.items():
        for trial in plan['trials']:
            found=[e for e in events if trial['start_ms']<=e['t_ms']<trial['end_ms']]
            downs=sum(e['action']=='down' for e in found);ups=len(found)-downs
            prompts=[c for c in plan['cues'] if c['trial']==trial['id']]
            shown=[presentations[c['id']] for c in prompts if c['id'] in presentations]
            late=any(p.get('hidden',False) or abs(p.get('shown_ms',0)-c['t_ms'])>150 for c in prompts if c['id'] in presentations for p in [presentations[c['id']]])
            # Imported logs may have no presentation report: never imply cues were seen.
            status='incomplete' if end_ms<trial['end_ms'] else 'count_match' if downs==trial['expected_down'] and ups==trial['expected_up'] else 'review'
            review=reviews.get(str(trial['id']),'unreviewed')
            if review=='mistake':status='excluded'
            rows.append(dict(trial=trial['id'],stream=source,device=device,down=downs,up=ups,
                             expected_down=trial['expected_down'],expected_up=trial['expected_up'],
                             extra_down=max(0,downs-trial['expected_down']),missing_down=max(0,trial['expected_down']-downs),
                             event_ids=[e['id'] for e in found],review=review,status=status,
                             cues_complete=len(shown)==len(prompts),cue_late=late,
                             interior_ups=sum(e['action']=='up' and trial['down_ms']+800<e['t_ms']<trial['up_ms']-600 for e in found) if plan['kind']=='hold' else 0))
    return dict(kind=plan['kind'],target=plan['target'],rows=rows,expected_trials=len(plan['trials']),
                timing_note=plan['timing_note'],note='回数一致は正常の確定ではありません。合図未確認・遅延・操作ミスの試行は判断から除いてください。')


def validate_guide_metadata(metadata):
    guide=metadata.get('guide')
    if guide is None:return
    if not isinstance(guide,dict) or guide!=build_guide(guide.get('kind'),guide.get('target')):
        raise ValueError('ガイド計画が不正です。')
    presentations=metadata.get('guide_presentations',[])
    if not isinstance(presentations,list) or len(presentations)>len(guide['cues']):raise ValueError('合図の記録が不正です。')
    seen=set()
    for p in presentations:
        if not isinstance(p,dict):raise ValueError('合図の記録が不正です。')
        i=p.get('cue_id');t=p.get('shown_ms')
        if type(i) is not int or not 1<=i<=len(guide['cues']) or i in seen or type(t) not in (float,int) or not math.isfinite(t) or not 0<=t<=86400000 or type(p.get('hidden',False)) is not bool:
            raise ValueError('合図の記録が不正です。')
        seen.add(i)
    reviews=metadata.get('guide_reviews',{})
    if not isinstance(reviews,dict) or any(k not in {str(t['id']) for t in guide['trials']} or v not in ('unreviewed','as_instructed','mistake') for k,v in reviews.items()):
        raise ValueError('試行の分類が不正です。')
