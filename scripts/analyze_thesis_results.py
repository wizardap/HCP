#!/usr/bin/env python3
"""
Analyze StructHCP and Cut-set CEGAR benchmark CSVs for UET-VNU Thesis Chapter 4:
  - Tables 4.2(b), 4.4(a)(b)(c) metrics (solved, TO, MO, t_50 [IQR], M_50/M_95, PAR-2, <=10s, <=100s)
  - STT 24: Per-instance diffs across same-branch configurations (general & cubic)
  - STT 27: Pairwise faster / slower / tie counts using |t_A - t_B| <= max(0.05s, 5% * min(t_A, t_B))
  - STT 29: Flinders 2,199 cubic per-|V| counts + t_50 / t_max (optional --flinders-csv)
  - STT 30: Wilcoxon signed-rank tests, pgfplots Cactus data, and hub threshold sensitivity (optional --hub-dir)
"""

import argparse
import csv
import glob
import json
import math
import os
import statistics
import sys
from collections import defaultdict, deque


def percentile(sorted_vals, p):
    if not sorted_vals:
        return 0.0
    k = (len(sorted_vals) - 1) * p
    f = math.floor(k)
    c = math.ceil(k)
    if f == c:
        return sorted_vals[int(k)]
    return sorted_vals[f] * (c - k) + sorted_vals[c] * (k - f)


def parse_fhcp_metadata(fhcp_dir):
    """Classify all 1,001 FHCP graphs into exact Chapter 3/4 structural families & density bins."""
    meta = {}
    for gid in range(1, 1002):
        path = os.path.join(fhcp_dir, f"graph{gid}.col")
        if not os.path.isfile(path):
            continue
        adj = defaultdict(set)
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                if line.startswith("e "):
                    parts = line.split()
                    if len(parts) >= 3:
                        u, v = int(parts[1]), int(parts[2])
                        if u != v:
                            adj[u].add(v)
                            adj[v].add(u)
        n = len(adj)
        m = sum(len(nbrs) for nbrs in adj.values()) // 2
        avg_d = (2.0 * m / n) if n else 0.0
        if avg_d < 4.0:
            density = "sparse"
        elif avg_d < 6.0:
            density = "intermediate"
        else:
            density = "dense"

        # Priority 1: High-degree clusters
        hubs = sum(1 for nbrs in adj.values() if len(nbrs) >= 400)
        if hubs in (5, 10):
            family = "high_degree"
        elif is_paired_chain(adj):
            family = "paired_chain"
        elif n >= 4 and all(len(nbrs) == 3 for nbrs in adj.values()):
            family = "cubic"
        else:
            family = "general"

        meta[gid] = {
            "n": n,
            "m": m,
            "avg_d": avg_d,
            "density": density,
            "family": family,
        }
    return meta


def is_paired_chain(raw_adj):
    """Exact mirror of src/decomp/alternating_pairs.rs::extract_alternating_pairs."""
    n = len(raw_adj)
    if n < 3:
        return False
    deg2 = sum(1 for nbrs in raw_adj.values() if len(nbrs) == 2)
    if deg2 / n < 0.15:
        return False

    # Mirror spqr_series contraction
    adj = {u: set(nbrs) for u, nbrs in raw_adj.items()}
    forced = {}  # (min(u,w), max(u,w)) -> path
    visited_deg2 = set()
    queue = deque(sorted(u for u, nbrs in adj.items() if len(nbrs) == 2))
    while queue:
        v = queue.popleft()
        if v not in adj or len(adj[v]) != 2 or v in visited_deg2:
            continue
        # Grow degree-2 path from v
        nbrs_v = sorted(adj[v])
        a, b = nbrs_v[0], nbrs_v[1]
        # Walk both sides
        def walk_side(start_prev, start_curr):
            chain = []
            prev, curr = start_prev, start_curr
            while curr in adj and len(adj[curr]) == 2 and curr != v:
                chain.append(curr)
                nbs = [x for x in adj[curr] if x != prev]
                if not nbs:
                    break
                prev, curr = curr, nbs[0]
            return chain, curr, prev

        left_chain, u_end, u_prev = walk_side(v, a)
        right_chain, w_end, w_prev = walk_side(v, b)
        if u_end == w_end or u_end == v or w_end == v:
            # Isolated cycle
            visited_deg2.add(v)
            visited_deg2.update(left_chain)
            visited_deg2.update(right_chain)
            continue
        interior = list(reversed(left_chain)) + [v] + right_chain
        for node in interior:
            adj.pop(node, None)
        adj[u_end].discard(interior[0])
        adj[w_end].discard(interior[-1])
        adj[u_end].add(w_end)
        adj[w_end].add(u_end)
        key = (min(u_end, w_end), max(u_end, w_end))
        forced[key] = [u_end] + interior + [w_end]
        for end_node in (u_end, w_end):
            if end_node in adj and len(adj[end_node]) == 2:
                queue.append(end_node)

    if not forced or len(adj) != len(forced) * 2:
        return False

    v_partner = {}
    pairs = sorted(forced.keys())
    for u, w in pairs:
        if u in v_partner or w in v_partner or u not in adj or w not in adj:
            return False
        v_partner[u] = w
        v_partner[w] = u

    color = {pairs[0][0]: 0, pairs[0][1]: 1}
    stack = [pairs[0][0], pairs[0][1]]
    while stack:
        curr = stack.pop()
        c = color[curr]
        vp = v_partner.get(curr)
        if vp is not None:
            if vp in color:
                if color[vp] == c:
                    return False
            else:
                color[vp] = 1 - c
                stack.append(vp)
        for nxt in adj[curr]:
            if nxt != vp:
                if nxt in color:
                    if color[nxt] == c:
                        return False
                else:
                    color[nxt] = 1 - c
                    stack.append(nxt)

    return len(color) == len(adj)


def expand_paths(patterns):
    paths = []
    for pat in patterns:
        matched = sorted(glob.glob(pat))
        paths.extend(matched if matched else ([pat] if os.path.isfile(pat) else []))
    return paths


def load_benchmark_csv(patterns, cutoff=1800.0):
    """Load per-graph dict[gid -> record] from run_benchmark.sh CSV(s) or Cut-set CSV."""
    paths = expand_paths(patterns)
    if not paths:
        return {}
    records = {}
    for path in paths:
        with open(path, "r", encoding="utf-8") as fh:
            reader = csv.DictReader(fh)
            for row in reader:
                if "graph_id" in row:
                    gid = int(row["graph_id"])
                    status = row["status"].strip().upper()
                    t_solve = float(row["solve_time_sec"]) if row.get("solve_time_sec") else 0.0
                    t_wall = float(row["total_wall_sec"]) if row.get("total_wall_sec") else t_solve
                    mem = float(row["memory_mb"]) if row.get("memory_mb") else 0.0
                    solved = status in ("SAT", "UNSAT")
                    t_val = t_wall if solved else cutoff
                elif "Problem" in row:
                    gid = int(row["Problem"])
                    status_raw = row["Status"].strip().upper()
                    solved = status_raw == "SATISFIABLE"
                    try:
                        t_val = float(row["Overall_Time_sec"]) if solved else cutoff
                    except ValueError:
                        t_val = cutoff
                    status = "SAT" if solved else ("TIMEOUT" if status_raw in ("TO", "TIMEOUT") or not solved else status_raw)
                    mem = 0.0
                else:
                    continue
                records[gid] = {
                    "gid": gid,
                    "status": status,
                    "solved": solved,
                    "time": t_val,
                    "mem": mem,
                }
    return records


def summarize_config(records, cutoff=1800.0):
    total = len(records)
    if total == 0:
        return None
    solved_recs = [r for r in records.values() if r["solved"]]
    solved_times = sorted(r["time"] for r in solved_recs)
    solved_mems = sorted(r["mem"] for r in solved_recs if r["mem"] > 0)
    to_cnt = sum(1 for r in records.values() if not r["solved"] and r["status"] == "TIMEOUT")
    mo_cnt = sum(1 for r in records.values() if not r["solved"] and r["status"] == "MEMOUT")
    other_cnt = total - len(solved_recs) - to_cnt - mo_cnt
    par2 = (sum(solved_times) + (total - len(solved_recs)) * 2.0 * cutoff) / total
    return {
        "total": total,
        "solved": len(solved_recs),
        "to": to_cnt,
        "mo": mo_cnt,
        "other": other_cnt,
        "t50": percentile(solved_times, 0.5),
        "q25": percentile(solved_times, 0.25),
        "q75": percentile(solved_times, 0.75),
        "m50": percentile(solved_mems, 0.5) if solved_mems else 0.0,
        "m95": percentile(solved_mems, 0.95) if solved_mems else 0.0,
        "le10": sum(1 for t in solved_times if t <= 10.0),
        "le100": sum(1 for t in solved_times if t <= 100.0),
        "par2": par2,
    }


def is_tie(ta, tb):
    return abs(ta - tb) <= max(0.05, 0.05 * min(ta, tb))


def pairwise_speed(rec_a, rec_b):
    shared = sorted(set(rec_a.keys()) & set(rec_b.keys()))
    shared = [g for g in shared if rec_a[g]["solved"] and rec_b[g]["solved"]]
    faster, slower, tied = 0, 0, 0
    for g in shared:
        ta, tb = rec_a[g]["time"], rec_b[g]["time"]
        if is_tie(ta, tb):
            tied += 1
        elif ta < tb:
            faster += 1
        else:
            slower += 1
    a_only = sum(1 for g in rec_a if rec_a[g]["solved"] and g in rec_b and not rec_b[g]["solved"])
    b_only = sum(1 for g in rec_b if rec_b[g]["solved"] and g in rec_a and not rec_a[g]["solved"])
    return {
        "shared": len(shared),
        "faster": faster,
        "slower": slower,
        "tied": tied,
        "a_only": a_only,
        "b_only": b_only,
    }


def wilcoxon_signed_rank(xs, ys):
    """Exact SciPy Wilcoxon if installed, else pure-Python tie-corrected normal approximation."""
    try:
        from scipy.stats import wilcoxon
        diffs = [x - y for x, y in zip(xs, ys) if abs(x - y) > 1e-12]
        if not diffs:
            return {"n_eff": 0, "stat": 0.0, "p": 1.0, "backend": "scipy"}
        res = wilcoxon(xs, ys, zero_method="wilcox", alternative="two-sided")
        return {"n_eff": len(diffs), "stat": float(res.statistic), "p": float(res.pvalue), "backend": "scipy"}
    except Exception:
        diffs = [(abs(x - y), 1 if x > y else -1) for x, y in zip(xs, ys) if abs(x - y) > 1e-12]
        n = len(diffs)
        if n == 0:
            return {"n_eff": 0, "stat": 0.0, "p": 1.0, "backend": "python-normal"}
        diffs.sort(key=lambda item: item[0])
        w_plus, w_minus = 0.0, 0.0
        tie_adj = 0.0
        i = 0
        while i < n:
            j = i
            while j + 1 < n and abs(diffs[j + 1][0] - diffs[i][0]) <= 1e-12:
                j += 1
            count = j - i + 1
            avg_rank = (i + 1 + j + 1) / 2.0
            for k in range(i, j + 1):
                if diffs[k][1] > 0:
                    w_plus += avg_rank
                else:
                    w_minus += avg_rank
            if count > 1:
                tie_adj += count * (count * count - 1)
            i = j + 1
        stat = min(w_plus, w_minus)
        mean = n * (n + 1) / 4.0
        var = (n * (n + 1) * (2 * n + 1) - tie_adj / 2.0) / 24.0
        if var <= 0:
            return {"n_eff": n, "stat": stat, "p": 1.0, "backend": "python-normal"}
        z = (stat - mean) / math.sqrt(var)
        p = math.erfc(abs(z) / math.sqrt(2.0))
        return {"n_eff": n, "stat": stat, "p": p, "backend": "python-normal"}


def main():
    parser = argparse.ArgumentParser(description="Analyze StructHCP benchmark results for Thesis Ch. 4")
    parser.add_argument("--default", nargs="*", default=[], help="CSVs/globs for default StructHCP")
    parser.add_argument("--no-selection", nargs="*", default=[], help="CSVs/globs for --no-selection")
    parser.add_argument("--original", nargs="*", default=[], help="CSVs/globs for --no-selection --no-contract")
    parser.add_argument("--sep-pairs", nargs="*", default=["results/benchmark_machine*/benchmark_results.csv"],
                        help="CSVs/globs for --enable-sep-pairs")
    parser.add_argument("--cutset", nargs="*",
                        default=["../cegar_2025_logs/logs/benchmark_20260921_160457/sat_metrics_all.csv"],
                        help="Cut-set CEGAR CSV(s)")
    parser.add_argument("--hub-dir", default="", help="Optional hub sensitivity results dir")
    parser.add_argument("--flinders-csv", default="", help="Optional Flinders cubic CSV")
    parser.add_argument("--fhcp-dir", default="FHCPCS-col", help="Directory containing graph1..1001.col")
    parser.add_argument("--out-dir", default="results/analysis_summary", help="Output report/data directory")
    args = parser.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    meta = parse_fhcp_metadata(args.fhcp_dir)
    fam_counts = defaultdict(int)
    for m in meta.values():
        fam_counts[m["family"]] += 1

    configs = [
        ("default", "StructHCP (mặc định)", args.default),
        ("no_selection", "Không chọn biểu diễn", args.no_selection),
        ("original", "SAT--CEGAR đồ thị gốc", args.original),
        ("sep_pairs", "StructHCP + tách cặp đỉnh", args.sep_pairs),
        ("cutset", "Cut-set CEGAR (all)", args.cutset),
    ]

    loaded = {}
    for key, label, pats in configs:
        recs = load_benchmark_csv(pats)
        if recs:
            loaded[key] = (label, recs)

    lines = ["# StructHCP Thesis Ch. 4 Analysis Report", ""]
    lines.append("## 0. FHCP Structural Family Verification")
    lines.append(
        f"- Total graphs parsed: `{len(meta)}` "
        f"(high_degree={fam_counts['high_degree']}, paired_chain={fam_counts['paired_chain']}, "
        f"cubic={fam_counts['cubic']}, general={fam_counts['general']})"
    )
    lines.append("")

    # Table 4.4(a) / 4.2(b)
    lines.append("## 1. Aggregate Outcomes (Tables 4.2b & 4.4a)")
    lines.append("| Config | N | Solved | TO | MO | <=10s | <=100s | t_50 [IQR] (s) | M_50/M_95 (MB) | PAR-2 |")
    lines.append("| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- | :--- | ---: |")
    for key, (label, recs) in loaded.items():
        s = summarize_config(recs)
        lines.append(
            f"| {label} | {s['total']} | {s['solved']} | {s['to']} | {s['mo']} | "
            f"{s['le10']} | {s['le100']} | {s['t50']:.2f} [{s['q25']:.2f}, {s['q75']:.2f}] | "
            f"{s['m50']:.0f}/{s['m95']:.0f} | {s['par2']:.1f} |"
        )
    lines.append("")

    # Table 4.4(b) Family breakdown
    lines.append("## 2. Structural Family Breakdown (Table 4.4b) & STT 24 Deviation Audit")
    for fam in ("high_degree", "paired_chain", "cubic", "general"):
        fam_gids = {g for g, m in meta.items() if m["family"] == fam}
        parts = []
        for key in ("default", "no_selection", "original", "sep_pairs"):
            if key in loaded:
                recs = {g: r for g, r in loaded[key][1].items() if g in fam_gids}
                s = summarize_config(recs)
                if s:
                    parts.append(f"{key}: {s['solved']}/{len(fam_gids)} (PAR-2={s['par2']:.1f})")
        lines.append(f"- `{fam}` (N={len(fam_gids)}): " + ", ".join(parts))

    if "default" in loaded and "no_selection" in loaded:
        def_r, nosel_r = loaded["default"][1], loaded["no_selection"][1]
        gen_diffs = [
            (g, def_r[g], nosel_r[g])
            for g in sorted(set(def_r) & set(nosel_r))
            if meta.get(g, {}).get("family") == "general" and def_r[g]["solved"] != nosel_r[g]["solved"]
        ]
        lines.append(f"- **STT 24 (`general`: default vs no_selection diffs)**: {len(gen_diffs)} graph(s)")
        for g, a, b in gen_diffs:
            lines.append(f"  - `graph{g}`: default={a['status']} ({a['time']:.2f}s, {a['mem']:.0f}MB) vs no_selection={b['status']} ({b['time']:.2f}s, {b['mem']:.0f}MB)")

    if "no_selection" in loaded and "original" in loaded:
        nosel_r, orig_r = loaded["no_selection"][1], loaded["original"][1]
        cub_diffs = [
            (g, nosel_r[g], orig_r[g])
            for g in sorted(set(nosel_r) & set(orig_r))
            if meta.get(g, {}).get("family") in ("cubic", "high_degree") and nosel_r[g]["solved"] != orig_r[g]["solved"]
        ]
        lines.append(f"- **STT 24 (`cubic/high_degree`: no_selection vs original diffs)**: {len(cub_diffs)} graph(s)")
        for g, a, b in cub_diffs:
            lines.append(f"  - `graph{g}` ({meta[g]['family']}): no_selection={a['status']} ({a['time']:.2f}s) vs original={b['status']} ({b['time']:.2f}s)")
    lines.append("")

    # STT 27 Pairwise speed + STT 30 Wilcoxon
    lines.append("## 3. Pairwise Speed Comparison (STT 27) & Wilcoxon Signed-Rank (STT 30)")
    lines.append("Tie tolerance: `|t_A - t_B| <= max(0.05s, 0.05 * min(t_A, t_B))`.")
    lines.append("")
    pairs = [
        ("default", "no_selection"),
        ("no_selection", "original"),
        ("default", "sep_pairs"),
        ("default", "cutset"),
        ("sep_pairs", "cutset"),
    ]
    for ka, kb in pairs:
        if ka not in loaded or kb not in loaded:
            continue
        la, ra = loaded[ka]
        lb, rb = loaded[kb]
        pw = pairwise_speed(ra, rb)
        common_all = sorted(set(ra) & set(rb))
        shared_solved = [g for g in common_all if ra[g]["solved"] and rb[g]["solved"]]
        w_shared = wilcoxon_signed_rank([ra[g]["time"] for g in shared_solved], [rb[g]["time"] for g in shared_solved])
        par2_a = [ra[g]["time"] if ra[g]["solved"] else 3600.0 for g in common_all]
        par2_b = [rb[g]["time"] if rb[g]["solved"] else 3600.0 for g in common_all]
        w_par2 = wilcoxon_signed_rank(par2_a, par2_b)
        lines.append(
            f"- **{la} vs {lb}**: shared={pw['shared']} "
            f"(faster={pw['faster']}, slower={pw['slower']}, tie={pw['tied']}; "
            f"only_A={pw['a_only']}, only_B={pw['b_only']}) | "
            f"Wilcoxon[shared]: n={w_shared['n_eff']}, W={w_shared['stat']:.1f}, p={w_shared['p']:.3e} ({w_shared['backend']}) | "
            f"Wilcoxon[PAR-2, N={len(common_all)}]: n={w_par2['n_eff']}, W={w_par2['stat']:.1f}, p={w_par2['p']:.3e}"
        )
    lines.append("")

    # Cactus plot .dat export
    cactus_path = os.path.join(args.out_dir, "cactus_pgfplots.dat")
    max_len = max((sum(1 for r in recs.values() if r["solved"]) for _, recs in loaded.values()), default=0)
    sorted_times_map = {
        key: sorted(r["time"] for r in recs.values() if r["solved"])
        for key, (_, recs) in loaded.items()
    }
    cols = list(sorted_times_map.keys())
    with open(cactus_path, "w", encoding="utf-8") as cf:
        cf.write("idx " + " ".join(cols) + "\n")
        for i in range(max_len):
            row_vals = [str(i + 1)]
            for k in cols:
                ts = sorted_times_map[k]
                row_vals.append(f"{ts[i]:.4f}" if i < len(ts) else "nan")
            cf.write(" ".join(row_vals) + "\n")
    lines.append(f"## 4. Cactus Plot Data\n- Exported pgfplots table to `{cactus_path}`.\n")

    # Optional Hub sensitivity
    if args.hub_dir and os.path.isdir(args.hub_dir):
        lines.append("## 5. Hub-Degree Threshold Sensitivity (STT 30)")
        map_path = os.path.join(args.hub_dir, "hub_sensitivity_map.json")
        if os.path.isfile(map_path):
            with open(map_path, "r", encoding="utf-8") as mf:
                hmap = json.load(mf)
            taus = hmap["taus"]
            union_gids = hmap["union_gids"]
            mapping = hmap["mapping"]
            unique_recs = {}
            for rt_str in hmap.get("unique_runs_by_tau", {}):
                csv_p = os.path.join(args.hub_dir, f"tau_{rt_str}", "benchmark_results.csv")
                unique_recs[int(rt_str)] = load_benchmark_csv([csv_p])
            def_recs = loaded["default"][1] if "default" in loaded else {}
            nosel_recs = loaded["no_selection"][1] if "no_selection" in loaded else {}

            lines.append(f"Reconstructed across `{len(union_gids)}` union graphs using deduplicated `hub_sensitivity_map.json`:")
            lines.append("| tau | Triggered (|Q| in {5,10}) | Available / " + str(len(union_gids)) + " | Solved | TO | MO | t_50 (s) | PAR-2 (union) |")
            lines.append("| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
            for t in taus:
                t_key = str(t)
                triggered = 0
                reconstructed = {}
                for gid in union_gids:
                    info = mapping[str(gid)][t_key]
                    src = info["source"]
                    if src != "no_selection":
                        triggered += 1
                    if src == "unique":
                        rt = info["run_tau"]
                        if gid in unique_recs.get(rt, {}):
                            reconstructed[gid] = unique_recs[rt][gid]
                    elif src == "default":
                        if gid in def_recs:
                            reconstructed[gid] = def_recs[gid]
                    elif src == "no_selection":
                        if gid in nosel_recs:
                            reconstructed[gid] = nosel_recs[gid]
                s = summarize_config(reconstructed)
                if s:
                    lines.append(
                        f"| {t} | {triggered} | {s['total']} | {s['solved']} | {s['to']} | {s['mo']} | {s['t50']:.2f} | {s['par2']:.1f} |"
                    )
                else:
                    lines.append(f"| {t} | {triggered} | 0 | 0 | 0 | 0 | 0.00 | 0.0 |")
        else:
            lines.append("| tau | Matched | Solved | t_50 (s) | PAR-2 (subset) |")
            lines.append("| ---: | ---: | ---: | ---: | ---: |")
            for sub in sorted(glob.glob(os.path.join(args.hub_dir, "tau_*"))):
                tau = int(os.path.basename(sub).replace("tau_", ""))
                csv_p = os.path.join(sub, "benchmark_results.csv")
                recs = load_benchmark_csv([csv_p])
                if not recs:
                    continue
                s = summarize_config(recs)
                lines.append(f"| {tau} | {s['total']} | {s['solved']} | {s['t50']:.2f} | {s['par2']:.1f} |")
        lines.append("")

    # Optional Flinders cubic
    if args.flinders_csv and os.path.isfile(args.flinders_csv):
        lines.append("## 6. Flinders Cubic Benchmark (STT 29)")
        by_v = defaultdict(list)
        with open(args.flinders_csv, "r", encoding="utf-8") as fh:
            for r in csv.DictReader(fh):
                by_v[int(r["vertices"])].append(r)
        lines.append("| |V| | Non-Ham | Cut-vertex UNSAT | Biconnected UNSAT | Ham SAT | t_50 (s) | t_max (s) |")
        lines.append("| ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
        for v in sorted(by_v):
            grp = by_v[v]
            cu = sum(1 for r in grp if r["status"] == "UNSAT" and r["unsat_stage"] == "cut_vertex")
            bu = sum(1 for r in grp if r["status"] == "UNSAT" and r["unsat_stage"] == "biconnected_cegar")
            sc = sum(1 for r in grp if r["status"] == "SAT")
            ts = [float(r["time_sec"]) for r in grp]
            lines.append(f"| {v} | {cu+bu} | {cu} | {bu} | {sc} | {statistics.median(ts):.4f} | {max(ts):.4f} |")
        lines.append("")

    report_path = os.path.join(args.out_dir, "summary_report.md")
    with open(report_path, "w", encoding="utf-8") as rf:
        rf.write("\n".join(lines) + "\n")
    print(f"[DONE] Wrote summary report to {report_path} and cactus data to {cactus_path}")


if __name__ == "__main__":
    main()
