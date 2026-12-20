#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""消融评分卡：python3 -I tests/ablation/grade.py <scores.json> <mapping.json> <prereg.json>
scores.json = {"random-id": {"judge": 0-10, "probe": 0-10}}（probe 缺省时取 mapping 里的同名键）。
按 prereg.json 的 composite 权重与 prune_rule 原文算复合分、各条件中位数与保留/删除决策。
"""
import json
import re
import statistics
import sys
from pathlib import Path


def load(path, label):
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
        if not isinstance(data, dict):
            raise ValueError("顶层须为 JSON 对象")
        return data
    except (OSError, ValueError) as e:
        raise ValueError("无法读取%s（%s）：%s: %s" % (label, path, type(e).__name__, e))


def number(v, label, lo=0.0, hi=10.0):
    if isinstance(v, bool) or not isinstance(v, (int, float)):
        raise ValueError("%s 须为数字（0-10），实为 %r" % (label, v))
    v = float(v)
    if not lo <= v <= hi:
        raise ValueError("%s 超出 0-10 区间：%s" % (label, v))
    return v


def parse_rule(rule, prereg):
    margins = [float(x) for x in re.findall(r"by\s*>=\s*([0-9]+(?:\.[0-9]+)?)\s*points", rule)]
    m = re.search(r"smallest set \(([A-Z])\)", rule)
    baseline = m.group(1) if m else prereg.get("baseline_condition", "C")
    margin = margins[0] if margins else float(prereg.get("margin", 2.0))
    a_margin = margins[1] if len(margins) > 1 else float(prereg.get("a_vs_b_margin", margin))
    return margin, a_margin, baseline


def main():
    if len(sys.argv) != 4:
        print(json.dumps({"error": "用法：python3 -I grade.py <scores.json> <mapping.json> <prereg.json>"},
                         ensure_ascii=False))
        return 2
    try:
        scores = load(sys.argv[1], "scores.json")
        mapping = load(sys.argv[2], "mapping.json")
        prereg = load(sys.argv[3], "prereg.json")
        formula = prereg.get("composite", {})
        pw = number(formula.get("probe_weight", 0.6), "prereg composite.probe_weight", 0, 1)
        jw = number(formula.get("judge_weight", 0.4), "prereg composite.judge_weight", 0, 1)
        if abs(pw + jw - 1.0) > 1e-9:
            raise ValueError("prereg 的 probe_weight + judge_weight 须等于 1")
        rule = prereg.get("prune_rule", "")
        if not isinstance(rule, str) or not rule:
            raise ValueError("prereg 缺少 prune_rule 原文")
        margin, a_margin, baseline = parse_rule(rule, prereg)
        conditions = list(prereg.get("conditions", ["A", "B", "C"]))
        expected = int(prereg.get("design", {}).get("composite_scores_per_condition",
                                                   prereg.get("replicate_count", 3) * 2))
        warnings = []
        per_run, by_cond = [], dict((c, []) for c in conditions)
        for rid, entry in sorted(scores.items()):
            if not isinstance(entry, dict):
                raise ValueError("scores.json 的 %s 须为对象" % rid)
            meta = mapping.get(rid)
            if not isinstance(meta, dict):
                warnings.append("%s 不在 mapping.json，已跳过" % rid)
                continue
            cond = meta.get("condition")
            if cond not in by_cond:
                warnings.append("%s 的 condition=%r 不在 prereg 条件表，已跳过" % (rid, cond))
                continue
            judge = number(entry.get("judge"), "%s 的 judge" % rid)
            probe_raw = entry.get("probe", meta.get("probe"))
            if probe_raw is None:
                raise ValueError("%s 缺 probe 分（scores.json 或 mapping.json 均未提供）" % rid)
            probe = number(probe_raw, "%s 的 probe" % rid)
            comp = round(pw * probe + jw * judge, 4)
            row = {"random_id": rid, "run-id": meta.get("run-id"), "condition": cond,
                   "task": meta.get("task"), "replicate": meta.get("replicate"),
                   "judge": judge, "probe": probe, "composite": comp}
            per_run.append(row)
            by_cond[cond].append(comp)
        medians = dict((c, round(statistics.median(v), 4) if v else None)
                       for c, v in by_cond.items())
        counts = dict((c, len(v)) for c, v in by_cond.items())
        incomplete = any(counts.get(c, 0) != expected for c in conditions)
        if incomplete:
            warnings.append("有条件的复合分数不足 %d 个，中位数按现有值计算" % expected)
        base_med = medians.get(baseline)
        if base_med is None:
            warnings.append("基准条件 %s 无分数，无法应用剪枝规则" % baseline)
        deltas = {}
        for c in conditions:
            if c != baseline and medians[c] is not None and base_med is not None:
                deltas[c + "_vs_" + baseline] = round(medians[c] - base_med, 4)
        if "A" in medians and "B" in medians and None not in (medians["A"], medians["B"]):
            deltas["A_vs_B"] = round(medians["A"] - medians["B"], 4)
        decisions = {}
        for c in conditions:
            med = medians[c]
            delta = deltas.get(c + "_vs_" + baseline)
            if c == baseline:
                decisions[c] = {"decision": "keep", "median": med, "delta_vs_baseline": 0.0,
                                "reason": "最小集基准（%s）恒留" % baseline}
            elif med is None or base_med is None:
                decisions[c] = {"decision": "delete", "median": med, "delta_vs_baseline": delta,
                                "reason": "无中位数/基准，无法证明超过 %s 达 %s 分" % (baseline, margin)}
            elif delta is None or delta < margin:
                decisions[c] = {"decision": "delete", "median": med, "delta_vs_baseline": delta,
                                "reason": "相对最小集 %s 仅领先 %s 分，未达 %s 分" % (baseline, delta, margin)}
            elif c == "A" and deltas.get("A_vs_B") is not None and deltas["A_vs_B"] < a_margin:
                decisions[c] = {"decision": "delete", "median": med, "delta_vs_baseline": delta,
                                "reason": "A 相对 B 仅领先 %s 分，未达 %s 分——改留 B" %
                                          (deltas["A_vs_B"], a_margin)}
            else:
                decisions[c] = {"decision": "keep", "median": med, "delta_vs_baseline": delta,
                                "reason": "相对最小集 %s 领先 %s 分，达标" % (baseline, delta)}
        card = {
            "prereg": {"composite_formula": formula.get("formula"), "probe_weight": pw,
                       "judge_weight": jw, "prune_rule": rule, "margin": margin,
                       "a_vs_b_margin": a_margin, "baseline": baseline,
                       "expected_scores_per_condition": expected,
                       "worker_model": prereg.get("worker_model"),
                       "judge_model": prereg.get("judge_model")},
            "per_run": per_run, "counts": counts, "medians": medians, "deltas": deltas,
            "decisions": decisions,
            "keep": [c for c in conditions if decisions[c]["decision"] == "keep"],
            "delete": [c for c in conditions if decisions[c]["decision"] == "delete"],
            "incomplete": incomplete, "warnings": warnings,
        }
        print(json.dumps(card, ensure_ascii=False, indent=2, sort_keys=False))
        return 0
    except ValueError as e:
        print(json.dumps({"error": "评分失败：%s" % e}, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    sys.exit(main())
