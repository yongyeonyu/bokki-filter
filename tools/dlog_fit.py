#!/usr/bin/env python3
"""Measures a log-to-normal conversion from pairs of shots of one scene, one in log and one in the camera's normal mode.

usage: dlog_fit.py --out dlog-action6.json --report report.json LOG.MP4 NORMAL.MP4 [LOG2.MP4 NORMAL2.MP4 ...]
Needs numpy and ffmpeg. Shots must come from a tripod at the same exposure; see docs/dlog-action6.md.

The model: stored value -> a rising curve per channel -> 3 x 3 matrix on linear Rec.709. Each pair is cut into a grid of cells.
A cell that isn't flat in both shots, or that is clipped, is dropped. Every fifth cell is held back and only used to score.
"""
import argparse, json, subprocess, sys
import numpy as np

KNOTS = 33
GRID = 48


def frame(path, seconds):
    size = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height",
                           "-of", "csv=p=0", path], capture_output=True, text=True, check=True).stdout.strip().split(",")[:2]
    w, h = int(size[0]), int(size[1])
    raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", str(seconds), "-i", path, "-frames:v", "1", "-f", "rawvideo",
                          "-vf", "scale=in_range=tv:in_color_matrix=bt709:out_range=pc:flags=neighbor,format=rgb48le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.uint16).reshape(h, w, 3).astype(np.float64) / 65535


def cells(image):
    h, w, _ = image.shape
    means, spreads = [], []
    for y in range(GRID):
        for x in range(GRID):
            part = image[y * h // GRID:(y + 1) * h // GRID, x * w // GRID:(x + 1) * w // GRID].reshape(-1, 3)
            means.append(part.mean(axis=0))
            spreads.append(part.std(axis=0).max())
    return np.array(means), np.array(spreads)


def rec709_to_linear(v):
    return np.where(v < 0.081, v / 4.5, ((v + 0.099) / 1.099) ** (1 / 0.45))


def linear_to_rec709(v):
    v = np.clip(v, 0, 1)
    return np.where(v < 0.018, v * 4.5, 1.099 * v ** 0.45 - 0.099)


def lab(linear):
    xyz = linear @ np.array([[0.4124, 0.3576, 0.1805], [0.2126, 0.7152, 0.0722], [0.0193, 0.1192, 0.9505]]).T
    t = np.maximum(xyz / np.array([0.9505, 1.0, 1.089]), 1e-9)
    f = np.where(t > 0.008856, np.cbrt(t), 7.787 * t + 16 / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], axis=-1)


def collect(pairs, seconds, flat):
    logs, normals, names = [], [], []
    for log_path, normal_path in pairs:
        log_means, log_spread = cells(frame(log_path, seconds))
        normal_means, normal_spread = cells(frame(normal_path, seconds))
        keep = (log_spread < flat) & (normal_spread < flat) & (normal_means.max(axis=1) < 0.97) & (normal_means.min(axis=1) > 0.02) & (log_means.max(axis=1) < 0.99)
        logs.append(log_means[keep])
        normals.append(normal_means[keep])
        names += [log_path] * int(keep.sum())
    return np.concatenate(logs), np.concatenate(normals), np.array(names)


def curve_values(params):
    """Rising by construction: a start plus positive steps."""
    return params[0] + np.concatenate([[0], np.cumsum(np.exp(params[1:]))])


def apply_model(log, curves, matrix):
    grid = np.linspace(0, 1, KNOTS)
    encoded = np.stack([np.interp(log[:, c], grid, curves[c]) for c in range(3)], axis=1)
    return rec709_to_linear(np.clip(encoded, 0, 1)) @ matrix.T


def fit(log, normal, rounds=40):
    target = rec709_to_linear(normal)
    grid = np.linspace(0, 1, KNOTS)
    matrix = np.eye(3)
    curves = np.stack([grid] * 3)
    for _ in range(rounds):
        # Curves with the matrix held: bring the target back through it, then fit each channel on its own.
        back = np.clip(target @ np.linalg.inv(matrix).T, 0, 1)
        wanted = linear_to_rec709(back)
        for c in range(3):
            order = np.argsort(log[:, c])
            x, y = log[order, c], wanted[order, c]
            basis = np.stack([np.interp(x, grid, np.eye(KNOTS)[k]) for k in range(KNOTS)], axis=1)
            smooth = np.diff(np.eye(KNOTS), 2, axis=0) * 0.15
            solved, *_ = np.linalg.lstsq(np.vstack([basis, smooth]), np.concatenate([y, np.zeros(KNOTS - 2)]), rcond=None)
            curves[c] = np.clip(np.maximum.accumulate(solved), 0, 1)
        # The matrix with the curves held, each row keeping white white.
        encoded = np.stack([np.interp(log[:, c], grid, curves[c]) for c in range(3)], axis=1)
        linear = rec709_to_linear(np.clip(encoded, 0, 1))
        solved, *_ = np.linalg.lstsq(linear, target, rcond=None)
        matrix = solved.T
    return curves, matrix


def score(log, normal, curves, matrix):
    delta = np.linalg.norm(lab(apply_model(log, curves, matrix)) - lab(rec709_to_linear(normal)), axis=1)
    return {"cells": int(len(delta)), "mean_de76": float(delta.mean()), "p95_de76": float(np.percentile(delta, 95)), "max_de76": float(delta.max())}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--seconds", type=float, default=1.0)
    parser.add_argument("--flat", type=float, default=0.02)
    parser.add_argument("clips", nargs="+")
    args = parser.parse_args()
    if len(args.clips) % 2:
        sys.exit("clips come in pairs: log then normal")
    pairs = list(zip(args.clips[::2], args.clips[1::2]))
    log, normal, names = collect(pairs, args.seconds, args.flat)
    if len(log) < 50:
        sys.exit(f"only {len(log)} usable cells: check the shots are flat, unclipped and lined up")
    held = np.arange(len(log)) % 5 == 0
    curves, matrix = fit(log[~held], normal[~held])
    report = {"fit": score(log[~held], normal[~held], curves, matrix), "held_back": score(log[held], normal[held], curves, matrix), "by_pair": {}}
    for name in sorted(set(names)):
        pick = held & (names == name)
        if pick.any():
            report["by_pair"][name] = score(log[pick], normal[pick], curves, matrix)
    report["curves"] = curves.tolist()
    report["matrix"] = matrix.tolist()
    with open(args.out, "w") as f:
        json.dump({"curves": curves.round(5).tolist(), "matrix": matrix.round(6).ravel().tolist()}, f)
    with open(args.report, "w") as f:
        json.dump(report, f, indent=1)
    print(json.dumps({k: report[k] for k in ("fit", "held_back", "by_pair")}, indent=1))


if __name__ == "__main__":
    main()
