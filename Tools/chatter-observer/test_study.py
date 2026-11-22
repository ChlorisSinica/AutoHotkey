import unittest
from analysis import analyze, validate_import
from study import study_button, timed_edges
import test_analysis
from test_analysis import event


def edges(sequence, **extra):
    return [event(i+1, t, action, key='XButton1', **extra) for i, (t, action) in enumerate(sequence)]


def trial(rows, ms=20, labels=None, end=1000):
    study = study_button(rows, 20, labels or {}, end)
    return next(r for r in study['replay'] if r['settle_ms'] == ms)


class StudyTests(unittest.TestCase):
    def test_press_bounce_cluster_and_short_press(self):
        study=study_button(edges([(0,'down'),(3,'up'),(8,'down'),(100,'up')]),20,{},200)
        self.assertEqual(study['bursts'][0]['duration_ms'],8)
        self.assertEqual(study['bursts'][0]['phase'],'press_edge')
        self.assertEqual(study['short_presses'][0]['duration_ms'],3)
        self.assertEqual(study['timing']['basis'],'receipt')

    def test_hold_release_cluster_does_not_claim_physical_intent(self):
        study=study_button(edges([(0,'down'),(500,'up'),(506,'down'),(800,'up')]),20,{},900)
        self.assertEqual(study['bursts'][0]['phase'],'hold_or_release')
        self.assertEqual(study['bursts'][0]['duration_ms'],6)

    def test_total_burst_can_exceed_pair_threshold(self):
        sequence=[(i*15,'down' if i%2==0 else 'up') for i in range(8)]
        study=study_button(edges(sequence),20,{},200)
        self.assertEqual(study['burst_durations_ms']['maximum'],105)

    def test_replay_merges_bounce_without_stuck_release(self):
        result=trial(edges([(0,'down'),(100,'up'),(106,'down'),(200,'up')]))
        self.assertEqual((result['output_down'],result['output_up'],result['merged_represses']),(1,1,1))
        self.assertFalse(result['held_at_end'])

    def test_replay_preserves_separated_clicks(self):
        result=trial(edges([(0,'down'),(50,'up'),(100,'down'),(150,'up')]))
        self.assertEqual((result['output_down'],result['output_up']),(2,2))

    def test_intended_fast_click_is_reported_as_loss(self):
        result=trial(edges([(0,'down'),(50,'up'),(60,'down'),(100,'up')]),labels={'3':'intentional'})
        self.assertEqual(result['intentional_suppressed'],1)
        self.assertEqual(result['suppressed_down_ids'],[3])

    def test_end_of_observation_does_not_invent_a_release(self):
        result=trial(edges([(0,'down'),(100,'up')]),end=110)
        self.assertEqual(result['output_up'],0)
        self.assertTrue(result['pending_up_at_end'])
        self.assertEqual(trial(edges([(0,'down'),(100,'up')]),end=120)['output_up'],1)

    def test_down_at_deadline_cancels_pending_release(self):
        result=trial(edges([(0,'down'),(100,'up'),(120,'down')]),end=150)
        self.assertEqual(result['merged_represses'],1)
        self.assertTrue(result['held_at_end'])
        self.assertFalse(result['pending_up_at_end'])

    def test_orphan_up_and_duplicate_down(self):
        result=trial(edges([(0,'up'),(30,'down'),(31,'down'),(70,'up')]))
        self.assertEqual(result['orphan_up'],1)
        self.assertEqual(result['duplicate_down'],1)
        self.assertEqual(result['output_down'],1)

    def test_native_clock_and_receipt_delay_are_separate(self):
        rows=edges([(0,'down'),(1,'up'),(2,'down'),(3,'up')])
        for row,stamp in zip(rows,[100,140,240,280]): row['native_time_ms']=stamp
        study=study_button(rows,20,{},200)
        self.assertEqual(study['timing']['basis'],'native')
        self.assertEqual(study['timing']['interval_difference_ms']['maximum'],99)
        self.assertEqual(study['short_presses'],[])
        self.assertEqual(study['bursts'],[])
        self.assertEqual(next(r for r in study['replay'] if r['settle_ms']==20)['output_down'],2)

    def test_native_clock_wrap(self):
        rows=edges([(0,'down'),(10,'up')])
        rows[0]['native_time_ms']=0xfffffffb;rows[1]['native_time_ms']=5
        timed, timing=timed_edges(rows)
        self.assertEqual(timed[1][1]-timed[0][1],10)
        self.assertEqual(timing['basis'],'native')

    def test_incomplete_or_reversed_native_clock_falls_back(self):
        rows=edges([(0,'down'),(10,'up')]);rows[0]['native_time_ms']=100
        self.assertEqual(timed_edges(rows)[1]['basis'],'receipt')
        rows[1]['native_time_ms']=99
        self.assertEqual(timed_edges(rows)[1]['invalid_native_intervals'],1)
        self.assertEqual(timed_edges(rows)[1]['basis'],'receipt')

    def test_study_obeys_stream_device_injection_and_range_filters(self):
        rows=edges([(0,'down'),(100,'up'),(105,'down'),(150,'up')])
        report=analyze(rows,start_ms=100,end_ms=155,observation_end_ms=1000)
        study=report['rows'][0]['study']
        r=next(r for r in study['replay'] if r['settle_ms']==20)
        self.assertEqual(r['orphan_up'],1)
        self.assertTrue(r['pending_up_at_end'])
        self.assertEqual(analyze(rows,stream='raw')['rows'],[])
        self.assertEqual(analyze(rows,device='absent')['rows'],[])
        for row in rows:row['injected']=True
        self.assertEqual(analyze(rows)['rows'],[])
        self.assertIn('study',analyze(rows,include_injected=True)['rows'][0])

    def test_non_xbuttons_unchanged(self):
        rows=[event(1,0,'down'),event(2,10,'up')]
        self.assertNotIn('study',analyze(rows)['rows'][0])

    def test_invalid_native_import_rejected(self):
        for value in [-1,0x100000000,True,'100']:
            rows=edges([(0,'down')]);rows[0]['native_time_ms']=value
            with self.assertRaises(ValueError):
                validate_import(dict(format='chatter-observer-v1',events=rows))


class StudyServiceTests(unittest.TestCase):
    setUp = test_analysis.ServiceTests.setUp
    request = test_analysis.ServiceTests.request

    def test_normal_down_can_be_classified_and_exported(self):
        rows=edges([(0,'down'),(50,'up'),(60,'down'),(100,'up')])
        self.request('/api/import',dict(format='chatter-observer-v1',events=rows,metadata={'duration_ms':200},labels={}))
        self.request('/api/label',dict(id=3,value='intentional'))
        report=self.request('/api/analysis')
        self.assertEqual(len(report['study_events']),2)
        exported=self.request('/api/export?format=report')
        study=exported['rows'][0]['study']
        self.assertEqual(study['intentional_down_labels'],1)
        self.assertEqual(next(r for r in study['replay'] if r['settle_ms']==20)['intentional_suppressed'],1)
        self.assertEqual(self.app.snapshot()['events'],rows)


if __name__=='__main__':unittest.main()
