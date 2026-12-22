//! Build pressure-sensitive felt-tip ribbons. Variation is a deterministic
//! function of distance along the stroke, so moving a mark preserves its ink.

use std::f32::consts::{FRAC_PI_2, PI, TAU};
use tiny_skia::{PathBuilder, Point};
use Point as P;

fn xy(x: f32, y: f32) -> P {
    P::from_xy(x, y)
}
fn mul(v: P, a: f32) -> P {
    xy(v.x * a, v.y * a)
}
fn normal(v: P) -> P {
    xy(-v.y, v.x)
}
fn unit(mut v: P) -> P {
    v.normalize();
    v
}
fn steps(length: f32) -> usize {
    (length / 1.8).ceil().clamp(2., 8192.) as usize
}

fn wave(len: f32) -> f32 {
    (len * 0.115).sin() * 0.56 + (len * 0.32).sin() * 0.27 + (len * 0.64).sin() * 0.17
}

fn sample(len: f32, position: impl Fn(f32) -> P) -> Vec<P> {
    let n = steps(len);
    (0..=n).map(|i| position(i as f32 / n as f32)).collect()
}

/// Follow one edge from start to end and the other in reverse. The normal
/// bisects neighboring tangents. Clamp the join so a reversal won't spike.
fn ribbon(out: &mut PathBuilder, path: &[P], width: f32, taper: bool) {
    let n = path.len();
    if n == 0 {
        return;
    }
    if n == 1 {
        out.push_circle(path[0].x, path[0].y, width * 0.5);
        return;
    }
    let mut back = Vec::with_capacity(n);
    let mut len = 0.;
    let mut prev = unit(path[1] - path[0]);
    let mut last_r = 0.;
    for (i, &pt) in path.iter().enumerate() {
        if i > 0 {
            len += pt.distance(path[i - 1]);
        }
        let next = if i + 1 < n {
            unit(path[i + 1] - pt)
        } else {
            prev
        };
        let dir = if prev.dot(next) < -0.95 {
            next
        } else {
            unit(prev + next)
        };
        let t = i as f32 / (n - 1) as f32;
        let pressure = if taper {
            0.7 + 0.32 * (t * PI).sin().max(0.).sqrt()
        } else {
            1.
        };
        let r =
            width * 0.5 * pressure * (1.0 + 0.075 * (len * 0.086).sin() + 0.052 * wave(len + 17.));
        let delta = mul(normal(dir), r / dir.dot(next).max(0.78));
        let upper = pt - delta;
        if i == 0 {
            out.push_circle(pt.x, pt.y, r);
            out.move_to(upper.x, upper.y);
        } else {
            out.line_to(upper.x, upper.y);
        }
        back.push(pt + delta);
        prev = next;
        last_r = r;
    }
    for pt in back.into_iter().rev() {
        out.line_to(pt.x, pt.y);
    }
    out.close();
    out.push_circle(path[n - 1].x, path[n - 1].y, last_r);
}

pub(super) fn freehand(out: &mut PathBuilder, points: &[(f32, f32)], size: f32) {
    let mut clean = Vec::with_capacity(points.len());
    let mut last = None;
    for &(x, y) in points {
        let p = xy(x, y);
        if last.is_some_and(|q| p.distance(q) < 0.12) {
            continue;
        }
        clean.push(p);
        last = Some(p);
    }
    if clean.len() < 2 {
        return ribbon(out, &clean, size, false);
    }
    if clean.len() == 2 {
        return line(out, clean[0], clean[1], size);
    }
    // Interpolating samples directly gives jagged corners on a trackpad.
    // Join the midpoints with quadratic curves using raw points as controls.
    let mut pts = vec![clean[0]];
    let mut start = clean[0];
    for i in 1..clean.len() {
        let mid = clean[i];
        let end = if i + 1 == clean.len() {
            mid
        } else {
            mul(mid + clean[i + 1], 0.5)
        };
        let n = steps(start.distance(mid) + mid.distance(end)).min(32);
        for j in 1..=n {
            let t = j as f32 / n as f32;
            let p = mul(start, (1. - t).powi(2)) + mul(mid, 2. * t * (1. - t)) + mul(end, t * t);
            if p.distance(*pts.last().unwrap()) > 0.02 {
                pts.push(p);
            }
        }
        start = end;
    }
    ribbon(out, &pts, size, true);
}

pub(super) fn line(out: &mut PathBuilder, a: P, b: P, size: f32) {
    let len = a.distance(b);
    if len < 0.01 {
        return out.push_circle(a.x, a.y, 0.5 * size);
    }
    let vector = b - a;
    let n = normal(unit(vector));
    let path = sample(len, |t| {
        let wobble = (wave(t * len) * 0.40 + 0.14) * (PI * t).sin();
        a + mul(vector, t) + mul(n, wobble)
    });
    ribbon(out, &path, size, true);
}

fn shaft(a: P, v: P, len: f32, bow: P, t: f32) -> P {
    a + mul(v, t) + mul(bow, 4. * t * (1. - t) * (1. + 0.06 * wave(t * len)))
}

fn bend(vector: P) -> P {
    mul(normal(unit(vector)), (vector.length() * 0.052).min(11.))
}

/// Sample the curved arrow shaft at a fraction in [0, 1] for selection
/// and erasing. Use the same centerline as the rendered arrow.
pub fn arrow_body(first: (f32, f32), last: (f32, f32), t: f32) -> (f32, f32) {
    let a = xy(first.0, first.1);
    let v = xy(last.0, last.1) - a;
    let len = v.length();
    let t = t.clamp(0., 1.);
    let pt = if len < 2. {
        a + mul(v, t)
    } else {
        shaft(a, v, len, bend(v), t)
    };
    (pt.x, pt.y)
}

pub(super) fn arrow(out: &mut PathBuilder, a: P, b: P, size: f32) {
    let v = b - a;
    let len = v.length();
    if len < 2. {
        return line(out, a, b, size);
    }
    let bow = bend(v);
    let curve = sample(len, |t| shaft(a, v, len, bow, t));
    ribbon(out, &curve, size, true);
    let u = unit(v - mul(bow, 2.2));
    let wing = (8. + size * 2.8).min(len * 0.4);
    for side in [-1., 1.] {
        let tail = mul(-u, wing * (1. + 0.04 * side)) + mul(normal(u), wing * side * 0.61);
        let wing_pts = sample(wing, |t| {
            b + mul(tail, t) + mul(normal(u), side * wing * 0.03 * (PI * t).sin())
        });
        ribbon(out, &wing_pts, size * 0.91, true);
    }
}

pub(super) fn rectangle(out: &mut PathBuilder, a: P, b: P, size: f32) {
    let x = a.x.min(b.x);
    let y = a.y.min(b.y);
    let w = (a.x - b.x).abs();
    let h = (a.y - b.y).abs();
    if w.min(h) < 0.2 {
        return line(out, a, b, size);
    }
    let r = (size * 1.25 + 3.).min(0.27 * w.min(h));
    let centers = [
        xy(x + w - r, y + r),
        xy(x + w - r, y + h - r),
        xy(x + r, y + h - r),
        xy(x + r, y + r),
    ];
    let mut pts = Vec::new();
    for (i, &center) in centers.iter().enumerate() {
        let angle = i as f32 * FRAC_PI_2;
        let arc = sample(FRAC_PI_2 * r, |t| {
            let theta = angle - FRAC_PI_2 * (1. - t);
            center + mul(xy(theta.cos(), theta.sin()), r)
        });
        pts.extend_from_slice(&arc[..arc.len() - 1]);
        let v = centers[(i + 1) % 4] - center;
        let dir = xy(angle.cos(), angle.sin());
        let len = v.length();
        let side = sample(len, |t| {
            center
                + mul(v, t)
                + mul(
                    dir,
                    r + 0.51 * wave(t * len + 7. * i as f32) * (PI * t).sin(),
                )
        });
        pts.extend_from_slice(&side[..side.len() - 1]);
    }
    pts.push(pts[0]);
    ribbon(out, &pts, size, false);
}

pub(super) fn ellipse(out: &mut PathBuilder, center: P, rx: f32, ry: f32, size: f32) {
    if rx.min(ry) < 0.2 {
        return line(out, center - xy(rx, ry), center + xy(rx, ry), size);
    }
    let loop_pts = sample(PI * (rx + ry) * 1.1, |t| {
        let a = -1.24 + (TAU + 0.45) * t;
        let (s, c) = a.sin_cos();
        let variation = -(a * 4. + 0.50).cos() * 0.74 + (a * 3.).sin() * 0.39;
        let drift = (1. - (t * 12.).min(1.)).powi(2) - ((t - 0.89).max(0.) / 0.11).powi(2);
        let overlap = drift * (ry * 0.098).min(size * 1.45);
        let dx = c * (rx + variation * (rx * 0.027).min(1.2));
        let dy = s * (ry + variation * (ry * 0.028).min(1.2) + overlap);
        center
            + xy(
                dx - s * (rx * 0.035).min(1.0),
                dy - c * (ry * 0.042).min(2.1),
            )
    });
    ribbon(out, &loop_pts, size, true);
}

/// An angled chisel nib leaves straight, slanted ends and a gently undulating
/// edge. Use a single outline to avoid bands of darker ink on short marks.
pub(super) fn highlight(out: &mut PathBuilder, a: P, b: P, width: f32) {
    let (a, b) = if a.x > b.x || (a.x == b.x && a.y > b.y) {
        (b, a)
    } else {
        (a, b)
    };
    let (a, b) = if a.distance(b) < 0.5 {
        (a - xy(1., 0.), a + xy(1., 0.))
    } else {
        (a, b)
    };
    let v = b - a;
    let len = v.length();
    let u = unit(v);
    let n = normal(u);
    let chisel = mul(u, width * 0.13);
    let edge = |sign: f32| {
        sample(len, |t| {
            let amount = width * 0.5 * (1. + 0.067 * wave(len * t + sign * 2.2));
            a + mul(v, t) + mul(n, sign * amount + 0.53 * wave(len * t)) + mul(chisel, sign)
        })
    };
    let top = edge(-1.);
    out.move_to(top[0].x, top[0].y);
    for p in top.iter().skip(1).chain(edge(1.).iter().rev()) {
        out.line_to(p.x, p.y);
    }
    out.close();
}
