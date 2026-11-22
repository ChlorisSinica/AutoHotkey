import unittest
from unittest.mock import patch
from urllib.error import HTTPError
import test_analysis
from test_analysis import event
from guide import build_guide, guide_report
from analysis import analyze, validate_import
from navigation import NavigationShield


def data(plan, events=None):
    return dict(format='chatter-observer-v1',events=events or [],metadata={'guide':plan,'duration_ms':plan['duration_ms']},labels={})


class GuideTests(unittest.TestCase):
    def test_plans_have_non_overlapping_windows_and_expected_cues(self):
        for kind,count,cues in [('single',20,40),('hold',5,10),('double',10,40)]:
            plan=build_guide(kind,'XButton2')
            self.assertEqual(len(plan['trials']),count);self.assertEqual(len(plan['cues']),cues)
            self.assertTrue(all(a['end_ms']<b['start_ms'] for a,b in zip(plan['trials'],plan['trials'][1:])))
            validate_import(data(plan))

    def test_extra_press_and_hold_release_are_flagged_not_diagnosed(self):
        plan=build_guide('hold','XButton1')
        rows=[event(1,2000,'down',key='XButton1'),event(2,4000,'up',key='XButton1'),event(3,4005,'down',key='XButton1'),event(4,6000,'up',key='XButton1')]
        report=guide_report(rows,{'guide':plan},plan['duration_ms'])
        row=report['rows'][0]
        self.assertEqual(row['extra_down'],1);self.assertEqual(row['interior_ups'],1)
        self.assertEqual(row['status'],'review');self.assertFalse(row['cues_complete'])

    def test_incomplete_trials_and_manual_mistakes(self):
        plan=build_guide('single','XButton2')
        row=guide_report([],{'guide':plan},2500)['rows'][0]
        self.assertEqual(row['status'],'incomplete')
        report=guide_report([],{'guide':plan,'guide_reviews':{'1':'mistake'}},plan['duration_ms'])
        self.assertEqual(report['rows'][0]['status'],'excluded')

    def test_matching_counts_do_not_hide_missing_or_late_cues(self):
        plan=build_guide('single','XButton1')
        rows=[event(1,2010,'down',key='XButton1'),event(2,2355,'up',key='XButton1')]
        metadata={'guide':plan,'guide_presentations':[{'cue_id':1,'shown_ms':2250},{'cue_id':2,'shown_ms':2350}]}
        row=guide_report(rows,metadata,plan['duration_ms'])['rows'][0]
        self.assertEqual(row['status'],'count_match');self.assertTrue(row['cues_complete']);self.assertTrue(row['cue_late'])

    def test_mapped_f15_support_excludes_key_repeat(self):
        rows=[event(1,2000,'down',kind='key',key='F15'),event(2,2300,'down',kind='key',key='F15'),event(3,2350,'up',kind='key',key='F15')]
        analysis=analyze(rows)
        self.assertEqual(analysis['rows'][0]['study']['key_repeats_excluded'],1)
        self.assertEqual(analysis['rows'][0]['study']['bursts'],[])
        report=guide_report(analysis['details'],{'guide':build_guide('single','F15')},10000)
        self.assertEqual(report['rows'][0]['down'],1)

    def test_import_rejects_corrupted_guidance(self):
        plan=build_guide('single','XButton1');session=data(plan)
        plan['cues'][0]['t_ms']='bad'
        with self.assertRaises(ValueError):validate_import(session)
        session=data(build_guide('single','XButton1'));session['metadata']['guide_presentations']=[{'cue_id':1,'shown_ms':float('nan')}]
        with self.assertRaises(ValueError):validate_import(session)

    def test_navigation_only_in_measurement_window(self):
        shield=NavigationShield()
        for key in ['XButton1','XButton2','F15','BrowserHome']:
            self.assertFalse(shield.block(key,'down',False))
            self.assertFalse(shield.block(key,'up',False))
            self.assertTrue(shield.block(key,'down',True))
            self.assertTrue(shield.block(key,'up',True))
            self.assertFalse(shield.block(key,'down',False))
        self.assertFalse(shield.block('LButton','down',True))
        self.assertFalse(shield.block('Escape','down',True))

    def test_owned_release_is_consumed_after_switching_window(self):
        shield=NavigationShield();self.assertTrue(shield.block('XButton2','down',True))
        self.assertTrue(shield.block('XButton2','up',False))
        self.assertFalse(shield.block('XButton2','up',False))


class GuideServiceTests(unittest.TestCase):
    setUp=test_analysis.ServiceTests.setUp
    request=test_analysis.ServiceTests.request

    def test_start_requires_baseline_confirmation_and_valid_navigation_scope(self):
        options=dict(guide_kind='single',guide_target='XButton1')
        with self.assertRaises(HTTPError):self.request('/api/start',options)
        options['ahk_stopped']=True;options['navigation_title']='Edge'
        with self.assertRaises(HTTPError):self.request('/api/start',options)
        self.assertEqual(self.app.phase,'idle')
        options['navigation_title']='Chatter Scope - measure 0123456789abcdef'
        with patch.object(self.app,'record'):
            self.request('/api/start',options)
            self.app.worker.join(2)
        self.assertEqual(self.app.metadata['duration_limit_seconds'],52)
        self.assertTrue(self.app.metadata['input_suppression'])

    def test_cues_and_trial_review_survive_save_load_and_export(self):
        plan=build_guide('single','F15')
        self.request('/api/import',data(plan))
        cue={'session_id':self.app.session_id,'cue_id':1,'shown_ms':2004}
        self.request('/api/guide-presentation',cue)
        self.request('/api/guide-presentation',cue)
        self.assertEqual(len(self.app.metadata['guide_presentations']),1)
        review={'session_id':self.app.session_id,'trial':1,'value':'mistake'}
        self.request('/api/guide-review',review)
        ident=self.app.folder.name
        self.request('/api/load',{'id':ident})
        report=self.request('/api/export?format=report')
        self.assertEqual(report['guide']['rows'][0]['status'],'excluded')
        self.assertEqual(report['metadata']['guide_presentations'][0]['shown_ms'],2004)
        with self.assertRaises(HTTPError):self.request('/api/guide-presentation',cue)
        with self.assertRaises(HTTPError):self.request('/api/guide-review',review)


if __name__=='__main__':unittest.main()
