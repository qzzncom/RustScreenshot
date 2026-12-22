//! A spatial pencil filter. The tip always lands on the newest pointer sample,
//! with no timer, extra frame of input, or delayed tail on mouse-up.
use tiny_skia::Point;

fn scaled(p: Point, s: f32) -> Point {
    Point::from_xy(p.x * s, p.y * s)
}

fn unit(mut p: Point) -> Point {
    p.normalize();
    p
}

// Estimate how likely the stroke is to have a deliberate bend. The chord
// should change heading, but both arms should have made steady progress.
fn bend(left: Point, right: Point, walk_l: f32, walk_r: f32) -> f32 {
    let (l, r) = (left.length(), right.length());
    let cosine = left.dot(right) / (l * r).max(0.0001);
    let turn = ((0.68 + cosine) / 0.54).clamp(0., 1.);
    let efficiency = (l / walk_l).min(r / walk_r);
    turn * ((efficiency - 0.57) / 0.29).clamp(0., 1.)
}

fn stabilize(samples: &[Point], i: usize) -> Point {
    let p = samples[i];
    let mut walk_l = 0.;
    let mut walk_r = 0.;
    let mut n = 0;
    let mut sum = Point::zero();
    let mut cumulative = Point::zero();
    let mut corner: f32 = 0.;
    // Use a symmetric neighborhood measured in logical points. Include at
    // least one pair even for sparse events. Cap work for dense trackpads.
    for k in 1..=i.min(samples.len() - 1 - i).min(20) {
        let left = samples[i - k];
        let right = samples[i + k];
        let dl = samples[i - k + 1].distance(left);
        let dr = samples[i + k - 1].distance(right);
        if k > 1 && (walk_l + dl > 7. || walk_r + dr > 7.) {
            break;
        }
        walk_l += dl;
        walk_r += dr;
        n = k;
        cumulative += (left - p) + (right - p);
        sum += cumulative;
        // Also look at intermediate scales so small loops don't collapse
        // when opposite sides fall inside the same smoothing window.
        if k >= 3 {
            corner = corner.max(bend(left - p, right - p, walk_l, walk_r));
        }
    }
    if n < 3 {
        corner = bend(samples[i - n] - p, samples[i + n] - p, walk_l, walk_r);
    }
    // Triangular weighting. Bound displacement even with irregular spacing.
    let mut delta = scaled(sum, (1. - corner) / ((n + 1) * (n + 1)) as f32);
    if delta.length() > 1.65 {
        delta.set_length(1.65);
    }
    p + delta
}

// Fixed-distance taps give the same physical smoothing radius for dense
// tablet input and the long segments left by a quick mouse gesture.
fn probes(mut points: impl Iterator<Item = Point>, origin: Point) -> [Point; 12] {
    let mut taps = [Point::zero(); 12];
    let mut pos = origin;
    let mut next = points.next().unwrap_or(pos);
    let mut walked = 0.;
    for (j, tap) in taps.iter_mut().enumerate() {
        let s = 2. * (j + 1) as f32;
        while walked + pos.distance(next) < s {
            walked += pos.distance(next);
            pos = next;
            if let Some(q) = points.next() {
                next = q;
            } else {
                break;
            }
        }
        let t = ((s - walked) / pos.distance(next).max(0.001)).clamp(0., 1.);
        *tap = (pos - origin) + scaled(next - pos, t);
    }
    taps
}

fn steady(samples: &[Point], idx: usize) -> (Point, f32) {
    let p = samples[idx];
    let l = probes(samples[..idx].iter().rev().copied(), p);
    let r = probes(samples[idx + 1..].iter().copied(), p);
    // Follow signed curvature over 40pt. Persistent changes in the same
    // direction define a corner or loop, while the two sides of a tooth
    // contribute opposite turns and cancel out.
    let mut angle = 0.;
    let mut travel = 0.;
    let mut previous = l[9];
    let mut tangent = Point::zero();
    for &q in l[..9].iter().rev().chain([&Point::zero()]).chain(&r[..10]) {
        let d = q - previous;
        if d.length() > 0.04 {
            if !tangent.is_zero() {
                let turn = tangent.cross(d).atan2(tangent.dot(d));
                angle += turn;
                travel += turn.abs();
            }
            tangent = d;
        }
        previous = q;
    }
    let coherence = angle.abs() / travel.max(0.001);
    let guard =
        ((angle.abs() - 1.05) / 0.48).clamp(0., 1.) * ((coherence - 0.38) / 0.40).clamp(0., 1.);
    let mut delta = Point::zero();
    let mut mass = 1.;
    for (i, weight) in [
        0.9862, 0.9460, 0.8825, 0.8007, 0.7066, 0.6065, 0.5063, 0.4111, 0.3247, 0.2494, 0.1863,
        0.1353,
    ]
    .into_iter()
    .enumerate()
    {
        delta += scaled(l[i] + r[i], weight);
        mass += 2. * weight;
    }
    let fade = (l[4].length().min(r[4].length()) / 3.).min(1.);
    (scaled(delta, fade / mass), guard)
}

pub(super) fn centerline(points: &[(f32, f32)], smoothing: u8) -> Vec<Point> {
    let level = smoothing.min(100);
    let strength = level.min(50) as f32 / 50.;
    let mut clean = Vec::with_capacity(points.len());
    for (i, &(x, y)) in points.iter().enumerate() {
        let p = Point::from_xy(x, y);
        if !p.is_finite() {
            return Vec::new();
        }
        if let Some(prev) = clean.last() {
            if p == *prev || (i + 1 < points.len() && p.distance(*prev) < 0.15 * strength) {
                continue;
            }
        }
        clean.push(p);
    }
    if clean.len() < 2 {
        return clean;
    }
    if level == 0 {
        // Vary pressure even on long straight segments. Extra samples stay
        // exactly on raw segments, preserving every turn and subpixel event.
        let mut path = vec![clean[0]];
        for &p in &clean[1..] {
            append(&mut path, p);
            if path.last() != Some(&p) {
                path.push(p);
            }
        }
        return path;
    }
    let mut knots = Vec::with_capacity(clean.len());
    knots.push(clean[0]);
    for idx in 1..clean.len() - 1 {
        let filtered = stabilize(&clean, idx);
        let p = if level < 50 {
            clean[idx] + scaled(filtered - clean[idx], strength)
        } else {
            filtered
        };
        if p.distance(*knots.last().unwrap()) > 0.04 {
            knots.push(p);
        }
    }
    if clean.last() != knots.last() {
        knots.push(*clean.last().unwrap());
    }
    // Above 50%, ease in a second pass over the first set of filtered knots.
    // It rechecks bends so steady arms and loops keep their original shape.
    if level > 50 && knots.len() > 2 {
        let extra = (level - 50) as f32 / 50.;
        let mut corrections = vec![(Point::zero(), 0.); knots.len()];
        for (idx, c) in corrections
            .iter_mut()
            .enumerate()
            .take(knots.len() - 1)
            .skip(1)
        {
            *c = steady(&knots, idx);
        }
        // Feather the transition from a corner to a smooth arm. Otherwise
        // changing the radius abruptly leaves a barb near a small loop.
        for i in 1..knots.len() {
            corrections[i].1 = corrections[i]
                .1
                .max(corrections[i - 1].1 - knots[i].distance(knots[i - 1]) / 18.);
        }
        for i in (0..knots.len() - 1).rev() {
            corrections[i].1 = corrections[i]
                .1
                .max(corrections[i + 1].1 - knots[i].distance(knots[i + 1]) / 18.);
        }
        for (k, (delta, guard)) in knots.iter_mut().zip(corrections) {
            *k += scaled(delta, extra * (1. - guard));
        }
    }
    // Round each join with a local quadratic. Limit its reach so a sparse
    // checkmark keeps its sharp tip instead of becoming a deep arc.
    let mut result = vec![knots[0]];
    for pts in knots.windows(3) {
        let p = pts[1];
        let prev = pts[0] - p;
        let next = pts[2] - p;
        let u = unit(prev);
        let v = unit(next);
        let cosine = -u.dot(v);
        let reach = 1.1 + 0.65 * cosine + 18. * cosine.max(0.).powi(2);
        let a = p + scaled(u, (prev.length() * 0.5).min(reach) * strength);
        let b = p + scaled(v, (next.length() * 0.5).min(reach) * strength);
        append(&mut result, a);
        let n = ((p.distance(a) + p.distance(b)) / 1.4)
            .ceil()
            .clamp(2., 32.) as usize;
        for j in 1..=n {
            let t = j as f32 / n as f32;
            let sample = p + scaled(a - p, (1. - t).powi(2)) + scaled(b - p, t * t);
            append(&mut result, sample);
        }
    }
    if knots.len() > 1 {
        let tip = *knots.last().unwrap();
        if result.len() > 1 && result.last().unwrap().distance(tip) < 0.04 {
            result.pop();
        }
        append(&mut result, tip);
        if result.last() != Some(&tip) {
            result.push(tip);
        }
    }
    result
}

fn append(out: &mut Vec<Point>, p: Point) {
    let prev = *out.last().unwrap();
    let len = p.distance(prev);
    if len < 0.04 {
        return;
    }
    let n = (len / 1.8).ceil().clamp(1., 128.) as usize;
    for i in 1..n {
        out.push(prev + scaled(p - prev, i as f32 / n as f32));
    }
    out.push(p);
}

/// Exact pencil centerline in logical points, suitable for selection and
/// erasing. Pass the original input samples, just as for drawing tool 1.
pub fn smooth_path(points: &[(f32, f32)]) -> Vec<(f32, f32)> {
    smooth_path_with_smoothing(points, 50)
}

/// Pencil centerline at the same percentage as [crate::draw_with_smoothing].
/// At zero the input polyline is preserved; coincident points draw a single dot.
pub fn smooth_path_with_smoothing(points: &[(f32, f32)], smoothing: u8) -> Vec<(f32, f32)> {
    if smoothing == 0 && points.iter().all(|(x, y)| x.is_finite() && y.is_finite()) {
        return points.to_vec();
    }
    centerline(points, smoothing)
        .into_iter()
        .map(|p| (p.x, p.y))
        .collect()
}
