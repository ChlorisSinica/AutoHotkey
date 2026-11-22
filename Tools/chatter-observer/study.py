"""Offline XButton study. Replay never suppresses or injects real input."""
import math
import statistics
from guide import TARGETS

SETTLE_WINDOWS = (0, 5, 10, 20, 30, 50, 80)


def stats(values):
    values = sorted(values)
    if not values:
        return dict(n=0, minimum=None, median=None, p95=None, maximum=None)
    return dict(n=len(values), minimum=round(values[0], 3),
                median=round(statistics.median(values), 3),
                p95=round(values[math.ceil(len(values)*.95)-1], 3), maximum=round(values[-1], 3))


def timed_edges(items):
    """Prefer a complete, ordered DWORD event clock; retain receipt-clock diagnostics."""
    edges = [e for e in items if e['action'] in ('down', 'up')]
    deltas, skew = [], []
    native_complete = bool(edges)
    invalid = 0
    for event in edges:
        stamp = event.get('native_time_ms')
        if type(stamp) is not int or not 0 <= stamp <= 0xffffffff:
            native_complete = False
    for previous, event in zip(edges, edges[1:]):
        a, b = previous.get('native_time_ms'), event.get('native_time_ms')
        if type(a) is not int or type(b) is not int or not 0 <= a <= 0xffffffff or not 0 <= b <= 0xffffffff:
            continue
        delta = (b-a) & 0xffffffff
        if delta >= 0x80000000:
            invalid += 1
            continue
        deltas.append(delta)
        skew.append(abs((event['t_ms']-previous['t_ms'])-delta))
    use_native = native_complete and not invalid
    clock = edges[0]['t_ms'] if edges else 0
    timed = []
    for index, event in enumerate(edges):
        if index:
            clock += deltas[index-1] if use_native else event['t_ms']-edges[index-1]['t_ms']
        timed.append((event, clock))
    return timed, dict(basis='native' if use_native else 'receipt',
                       native_complete=native_complete, invalid_native_intervals=invalid,
                       interval_difference_ms=stats(skew))


def replay_release_guard(timed, settle_ms, labels, horizon):
    """Immediate Down; defer Up, cancel it when Down returns at/before its deadline."""
    held, pending = False, None
    down_count = up_count = merged = duplicates = orphans = 0
    suppressed = []
    for event, moment in timed:
        if pending is not None and pending < moment:
            held, pending = False, None
            up_count += 1
        if event['action'] == 'down':
            if held:
                suppressed.append(event['id'])
                if pending is not None:
                    merged += 1
                else:
                    duplicates += 1
                pending = None
            else:
                held = True
                down_count += 1
        elif held:
            pending = moment + settle_ms
        else:
            orphans += 1
    if pending is not None and pending <= horizon:
        held, pending = False, None
        up_count += 1
    return dict(settle_ms=settle_ms, output_down=down_count, output_up=up_count,
                merged_represses=merged, duplicate_down=duplicates, orphan_up=orphans,
                suppressed_down_ids=suppressed,
                intentional_suppressed=sum(labels.get(str(i)) == 'intentional' for i in suppressed),
                suspected_suppressed=sum(labels.get(str(i)) == 'suspected' for i in suppressed),
                held_at_end=held, pending_up_at_end=pending is not None)


def study_button(items, threshold, labels, observation_end_ms=None):
    # Keyboard autorepeat is not a separate physical press.
    filtered, held_key, repeats = [], False, 0
    for e in items:
        if e['kind']=='key':
            if e['action']=='down' and held_key:
                repeats+=1
                continue
            held_key=e['action']=='down'
        filtered.append(e)
    timed, timing = timed_edges(filtered)
    short_presses, bursts, clusters = [], [], []
    cluster = []
    down_at = None
    for event, moment in timed:
        if cluster and moment-cluster[-1][1] > threshold:
            clusters.append(cluster)
            cluster = []
        cluster.append((event, moment))
        if event['action'] == 'down' and down_at is None:
            down_at = (event, moment)
        elif event['action'] == 'up' and down_at is not None:
            duration = moment-down_at[1]
            if duration <= threshold:
                short_presses.append(dict(down_id=down_at[0]['id'], up_id=event['id'],
                                          duration_ms=round(duration, 3)))
            down_at = None
    if cluster:
        clusters.append(cluster)
    previous_action = None
    for cluster in clusters:
        downs = sum(e['action'] == 'down' for e, _ in cluster)
        ups = len(cluster)-downs
        if downs > 1 or ups > 1 or (cluster[0][0]['action'] == 'up' and downs and previous_action == 'down'):
            first = cluster[0][0]
            phase = 'press_edge' if first['action'] == 'down' and previous_action != 'down' else 'hold_or_release'
            bursts.append(dict(start_ms=first['t_ms'], end_ms=cluster[-1][0]['t_ms'],
                               duration_ms=round(cluster[-1][1]-cluster[0][1], 3), phase=phase,
                               event_ids=[e['id'] for e, _ in cluster], down_events=downs, up_events=ups))
        previous_action = cluster[-1][0]['action']
    horizon = timed[-1][1] if timed else 0
    if timed and observation_end_ms is not None:
        horizon += max(0, observation_end_ms-timed[-1][0]['t_ms'])
    return dict(timing=timing, bursts=bursts, key_repeats_excluded=repeats,
                burst_durations_ms=stats([b['duration_ms'] for b in bursts]),
                short_presses=short_presses,
                short_press_durations_ms=stats([p['duration_ms'] for p in short_presses]),
                intentional_down_labels=sum(e['action'] == 'down' and labels.get(str(e['id'])) == 'intentional' for e, _ in timed),
                replay=[replay_release_guard(timed, ms, labels, horizon) for ms in SETTLE_WINDOWS],
                notes=['局面はイベント列からの推定。保持中の偽解放と本当の解放後の再押下は操作記録と照合してください。',
                       '短い押下・バーストには正常な高速入力も含まれます。',
                       '試算はDown即時・Up遅延方式のみ。抑止数は正解数ではありません。',
                       '意図した入力の抑止数は手動分類済みDownのみ。0件でも誤抑止なしとは限りません。',
                       '範囲外の入力は引き継がず、観測終了より後の解放は未確定のまま扱います。'])
