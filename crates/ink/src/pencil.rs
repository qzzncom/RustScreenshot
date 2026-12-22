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

pub(super) fn centerline(points: &[(f32, f32)]) -> Vec<Point> {
    let mut clean = Vec::with_capacity(points.len());
    for (i, &(x, y)) in points.iter().enumerate() {
        let p = Point::from_xy(x, y);
        if !p.is_finite() {
            return Vec::new();
        }
        if let Some(prev) = clean.last() {
            if p == *prev || (i + 1 < points.len() && p.distance(*prev) < 0.15) {
                continue;
            }
        }
        clean.push(p);
    }
    if clean.len() < 2 {
        return clean;
    }
    let mut knots = Vec::with_capacity(clean.len());
    knots.push(clean[0]);
    for idx in 1..clean.len() - 1 {
        let p = stabilize(&clean, idx);
        if p.distance(*knots.last().unwrap()) > 0.04 {
            knots.push(p);
        }
    }
    if clean.last() != knots.last() {
        knots.push(*clean.last().unwrap());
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
        let a = p + scaled(u, (prev.length() * 0.5).min(reach));
        let b = p + scaled(v, (next.length() * 0.5).min(reach));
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
    centerline(points).into_iter().map(|p| (p.x, p.y)).collect()
}
