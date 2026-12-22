use super::*;
use std::io::BufReader;
use Tool::*;

fn white() -> Editor {
    Editor::new(vec![255; 128 * 96 * 4], 128, 96, 1.).unwrap()
}

fn mark(e: &mut Editor, tool: Tool, a: Pt, b: Pt, color: u32) {
    e.begin(tool, a, color, 2.);
    e.drag(b);
    e.end();
}

fn pixel(e: &mut Editor, x: usize, y: usize) -> [u8; 4] {
    let start = (y * e.frame.w + x) * 4;
    e.render()[start..start + 4].try_into().unwrap()
}

#[test]
fn image_and_region_validation() {
    assert!(Editor::new(vec![], 0, 1, 1.).is_none());
    assert!(Editor::new(vec![255; 4], 1, 1, 0.).is_none());
    assert!(Editor::new(vec![255; 4], 1, 1, f32::NAN).is_none());
    assert!(Editor::new(vec![255; 4], u32::MAX, u32::MAX, 1.).is_none());
    let mut e = white();
    for b in [
        [-4., 0., 3., 1.],
        [120., 96., 1., 1.],
        [0., 0., 0., 1.],
        [1., 1., f32::NAN, 1.],
    ] {
        assert!(e.crop(b).is_none());
    }
    e.begin(Line, (f32::NAN, 0.), 0, 1.);
    e.end();
    assert_eq!(e.count(), 0);
}

#[test]
fn retina_crop_and_png_match_visible_composite() {
    let mut e = Editor::new(vec![255; 16 * 12 * 4], 16, 12, 2.).unwrap();
    mark(&mut e, Fill, (1., 1.), (4., 3.), 0xff8000);
    let rect = [-1., 0.5, 5., 2.5];
    let (width, height, pixels) = e.crop(rect).unwrap();
    assert_eq!((width, height), (8, 5));
    assert_eq!(&pixels[..4], &[255; 4]);
    assert_eq!(&pixels[pixels.len() - 4..], &[255, 128, 0, 255]);
    let dir = std::env::temp_dir().join(format!("jp-editor-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join("编辑器·测试.png");
    e.save_png(&path, rect).unwrap();
    // Invalid crops must not truncate a previously saved file.
    assert!(e.save_png(&path, [1., 1., 0., 0.]).is_err());
    let mut reader = png::Decoder::new(BufReader::new(File::open(&path).unwrap()))
        .read_info()
        .unwrap();
    let mut data = vec![0; reader.output_buffer_size()];
    let info = reader.next_frame(&mut data).unwrap();
    assert_eq!((info.width, info.height), (width, height));
    assert_eq!(data, pixels);
    std::fs::remove_file(&path).unwrap();
    std::fs::remove_dir(dir).unwrap();
}

#[test]
fn independent_opacity_keeps_redactions_opaque() {
    let mut e = white();
    mark(&mut e, Line, (2., 10.), (105., 10.), 0);
    mark(&mut e, Marker, (2., 25.), (105., 25.), 0x0088ff);
    mark(&mut e, Number, (40., 64.), (40., 64.), 0xff5500);
    mark(&mut e, Fill, (112., 2.), (124., 85.), 0x010203);
    let initial = e.render().to_vec();
    let has_ink = |e: &mut Editor, y, h| {
        e.crop([0., y, 100., h])
            .unwrap()
            .2
            .iter()
            .any(|&v| v != 255)
    };
    for i in 0..=3 {
        e.set_opacity(Opacity {
            lines: f32::from(i == 0),
            numbers: f32::from(i == 1),
            marker: f32::from(i == 2),
        });
        assert_eq!(has_ink(&mut e, 1., 15.), i == 0);
        assert_eq!(has_ink(&mut e, 43., 45.), i == 1);
        assert_eq!(has_ink(&mut e, 16., 24.), i == 2);
        assert_eq!(pixel(&mut e, 117, 8), [1, 2, 3, 255]);
    }
    e.set_opacity(Opacity::default());
    assert_eq!(e.render(), initial);
    assert_eq!(e.undo.len(), 4);
}

#[test]
fn numbered_steps_undo_redo_branch_and_clear() {
    let mut e = white();
    for n in 1..=3 {
        e.begin(Number, (28. * n as f32, 40.), 0, 2.);
        e.end();
        assert_eq!(e.scene.layers.last().unwrap().number, n);
    }
    let before = e.render().to_vec();
    assert!(e.undo());
    assert_eq!(e.count(), 2);
    assert!(e.redo());
    assert_eq!(e.render(), before);
    e.undo();
    mark(&mut e, Number, (20., 30.), (20., 90.), 0);
    assert_eq!(e.scene.layers.last().unwrap().number, 3);
    assert!(!e.can_redo());
    e.clear();
    assert_eq!(e.count(), 0);
    e.undo();
    assert_eq!(e.count(), 3);
    e.redo();
    mark(&mut e, Number, (30., 32.), (30., 32.), 0);
    assert_eq!(e.scene.layers[0].number, 1);
}

#[test]
fn preview_cache_commit_cancel_and_z_order() {
    let mut e = white();
    mark(&mut e, Fill, (1., 1.), (50., 50.), 0xff0000);
    mark(&mut e, Fill, (32., 1.), (72., 50.), 0x00ff00);
    assert_eq!(pixel(&mut e, 40, 10), [0, 255, 0, 255]);
    let original = e.render().to_vec();
    e.begin(Move, (16., 12.), 0, 0.);
    e.drag((60., 12.));
    assert_eq!(pixel(&mut e, 54, 10), [0, 255, 0, 255]);
    assert_eq!(pixel(&mut e, 89, 10), [255, 0, 0, 255]);
    e.cancel();
    assert_eq!(e.render(), original);
    e.begin(Move, (14., 10.), 0, 0.);
    e.drag((24., 10.));
    let first = e.render().to_vec();
    e.drag((30., 10.));
    let preview = e.render().to_vec();
    assert_ne!(first, preview);
    e.end();
    assert_eq!(e.render(), preview);
    assert_eq!(e.index(), Some(0));
    e.reorder(1);
    assert_eq!(e.index(), Some(1));
    assert_eq!(pixel(&mut e, 40, 10), [255, 0, 0, 255]);
    e.set_color(0x123456);
    assert_eq!(pixel(&mut e, 40, 10), [0x12, 0x34, 0x56, 255]);
    e.undo();
    e.undo();
    assert_eq!(e.render(), preview);
    e.undo();
    assert_eq!(e.render(), original);
}

#[test]
fn eraser_interpolates_and_groups_the_whole_gesture() {
    let mut e = white();
    for x in [20., 40., 60., 80., 100.] {
        mark(&mut e, Line, (x, 10.), (x, 80.), 0x401030);
    }
    let original = e.render().to_vec();
    mark(&mut e, Erase, (1., 30.), (120., 30.), 0);
    assert_eq!(e.count(), 0);
    assert!(e.render().iter().all(|&c| c == 255));
    assert!(e.undo());
    assert_eq!(e.count(), 5);
    assert_eq!(e.render(), original);
}

#[test]
fn text_uses_alpha_at_display_scale_and_updates_color_size() {
    let mut e = Editor::new(vec![255; 40 * 36 * 4], 40, 36, 2.).unwrap();
    e.text(
        (2., 2.),
        &[0, 0, 0, 0, 0, 0, 0, 128, 0, 0, 0, 255],
        3,
        1,
        0,
        2.,
    );
    e.select(Some(0));
    let (tool, bounds, _, _) = e.selection().unwrap();
    assert_eq!(tool, Text);
    assert_eq!(bounds, [2., 2., 1.5, 0.5]);
    assert_eq!(pixel(&mut e, 4, 4), [255; 4]);
    assert_eq!(pixel(&mut e, 5, 4), [127, 127, 127, 255]);
    assert_eq!(pixel(&mut e, 6, 4), [0, 0, 0, 255]);
    e.set_color(0xff00ff);
    e.set_size(11.); // 18 pt to 36 pt
    assert_eq!(e.selection().unwrap().1, [2., 2., 3., 1.]);
    assert_eq!(pixel(&mut e, 9, 5), [255, 0, 255, 255]);
    e.translate((-4., 0.));
    assert_eq!(pixel(&mut e, 1, 5), [255, 0, 255, 255]);
    e.delete();
    assert_eq!(e.count(), 0);
    e.undo();
    assert_eq!(e.index(), Some(0));
}

#[test]
fn blur_and_mosaic_clip_to_bounds_without_leaking_alpha() {
    for tool in [Blur, Mosaic] {
        for size in [1., 8., 64.] {
            let mut src = vec![255; 48 * 32 * 4];
            for (i, p) in src.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                let c = if (i / 48 + i % 48) % 2 == 0 { 0 } else { 255 };
                *p = [c, c, c, 255];
            }
            let mut e = Editor::new(src.clone(), 48, 32, 1.).unwrap();
            e.set_opacity(Opacity {
                lines: 0.,
                numbers: 0.,
                marker: 0.,
            });
            e.begin(tool, (42., 28.), 0, size);
            e.drag((-10., -10.));
            e.end();
            let frame = e.render();
            for (i, p) in frame.as_chunks::<4>().0.iter().enumerate() {
                assert_eq!(p[3], 255);
                if i % 48 >= 42 || i / 48 >= 28 {
                    assert_eq!(p, &src[4 * i..4 * (i + 1)]);
                } else {
                    assert!(p[0] > 85 && p[0] < 170);
                }
            }
            e.undo();
            assert_eq!(e.render(), src);
        }
    }
}

#[test]
fn curved_arrow_selection_follows_the_actual_ink() {
    let mut e = Editor::new(vec![255; 640 * 120 * 4], 640, 120, 1.).unwrap();
    let (a, b) = ((3., 50.), (602., 50.));
    mark(&mut e, Arrow, a, b, 0);
    e.begin(Move, jieping_ink::arrow_body(a, b, 0.5), 0, 2.);
    e.end();
    assert_eq!(e.index(), Some(0));
    e.set_size(6.);
    assert_eq!(e.selection().unwrap().3, 6.);
}

#[test]
fn ffi_null_and_layer_lifecycle() {
    use super::ffi::*;
    use std::ptr::{null, null_mut};
    unsafe {
        jp_free(null_mut());
        assert!(jp_new(null(), 64, 64, 1.).is_null());
        assert_eq!(jp_count(null_mut()), 0);
        assert!(jp_render(null_mut()).is_null());
        let data = vec![255; 64 * 64 * 4];
        let e = jp_new(data.as_ptr(), 64, 64, 1.);
        assert!(!e.is_null());
        jp_begin(e, 8, 12., 14., 0x010203, 2.);
        jp_drag(e, 32., 34.);
        jp_end(e);
        jp_begin(e, -1, 3., 4., 0, 1.);
        assert_eq!(jp_count(e), 1);
        jp_select(e, 0);
        let mut bounds = [0.; 4];
        assert_eq!(jp_selection(e, bounds.as_mut_ptr()), 8);
        assert_eq!(bounds, [12., 14., 20., 20.]);
        assert_eq!(jp_selected_color(e), 0x010203);
        assert_eq!(jp_kind(e, -1), 0);
        assert_eq!(jp_index(e), 0);
        jp_delete(e);
        assert_eq!(jp_count(e), 0);
        assert!(jp_undo(e));
        assert!(jp_redo(e));
        jp_free(e);
    }
}

#[test]
fn retina_blur_handles_partial_tiles_and_preserves_border() {
    let (w, h) = (327usize, 331usize);
    let mut source = vec![255; w * h * 4];
    for (i, px) in source.as_chunks_mut::<4>().0.iter_mut().enumerate() {
        // Smooth ramp with a high-frequency pattern in the green channel.
        *px = [
            (i % w / 2) as u8,
            if (i / w + i % w) % 2 == 0 { 0 } else { 255 },
            (i / w / 2) as u8,
            255,
        ];
    }
    let mut e = Editor::new(source.clone(), w as u32, h as u32, 2.).unwrap();
    for (rw, rh) in [(320, 320), (319, 321), (322, 323), (325, 326)] {
        mark(
            &mut e,
            Blur,
            (0.5, 1.5),
            ((rw + 1) as f32 / 2., (rh + 3) as f32 / 2.),
            0,
        );
        let actual = e.render().as_chunks::<4>().0;
        for (i, (src, dst)) in source.as_chunks::<4>().0.iter().zip(actual).enumerate() {
            let (x, y) = (i % w, i / w);
            if (1..rw + 1).contains(&x) && (3..rh + 3).contains(&y) {
                assert_eq!(dst[3], 255);
                assert!(dst[0].abs_diff(src[0]) <= 8);
                assert!(dst[2].abs_diff(src[2]) <= 8);
                assert!(dst[1].abs_diff(128) <= 28);
            } else {
                assert_eq!(src, dst);
            }
        }
        e.undo();
    }
}

#[test]
fn cached_render_matches_replay_through_mixed_edits() {
    fn check(e: &mut Editor) {
        let mut fresh = e.source.clone();
        for layer in &e.scene.layers {
            e.frame
                .draw(&mut fresh, &e.source, layer, e.opacity, e.smoothing);
        }
        assert!(e.render() == fresh);
    }
    let mut e = white();
    for kind in 1..=10 {
        let t = Tool::try_from(kind).unwrap();
        e.begin(t, (15., 6. * kind as f32), 0xaa8899, 2.);
        check(&mut e);
        e.drag((50., 40.));
        check(&mut e);
        e.drag((75., 65.));
        check(&mut e);
        e.end();
        check(&mut e);
    }
    e.begin(Move, (50., 62.), 0, 2.);
    e.drag((100., 70.));
    check(&mut e);
    e.set_opacity(Opacity {
        lines: 0.3,
        numbers: 0.7,
        marker: 0.15,
    });
    check(&mut e);
    e.cancel();
    check(&mut e);
    e.select(Some(4));
    e.reorder(9);
    check(&mut e);
    e.translate((3., -3.));
    check(&mut e);
    e.delete();
    check(&mut e);
    while e.undo() {
        check(&mut e);
    }
    while e.redo() {
        check(&mut e);
    }
}

#[test]
fn editable_labels_roundtrip_utf8_and_replace_in_place() {
    use super::ffi::*;
    unsafe {
        let source = vec![255; 64 * 64 * 4];
        let mask = vec![255; 12 * 12 * 4];
        let e = jp_new(source.as_ptr(), 64, 64, 1.);
        assert!(!e.is_null());
        {
            let title = CString::new("去海边 🐚").unwrap();
            assert!(jp_label(
                e,
                1.,
                1.,
                mask.as_ptr(),
                12,
                12,
                0x00aa00,
                2.,
                title.as_ptr(),
                false
            ));
        }
        jp_begin(e, 8, 8., 8., 0xee0000, 2.);
        jp_drag(e, 20., 20.);
        jp_end(e);
        jp_select(e, 0);
        assert_eq!(
            CStr::from_ptr(jp_label_text(e)).to_str().unwrap(),
            "去海边 🐚"
        );
        let first = (*e).render().to_vec();
        assert!(jp_label(
            e,
            2.,
            3.,
            mask.as_ptr(),
            12,
            12,
            0x0000cc,
            3.,
            c"盖个章".as_ptr(),
            true
        ));
        assert_eq!(jp_count(e), 2);
        assert_eq!(jp_index(e), 0);
        assert_eq!(CStr::from_ptr(jp_label_text(e)), c"盖个章");
        assert_eq!(pixel(&mut *e, 4, 4), [0, 0, 0xcc, 255]);
        assert_eq!(pixel(&mut *e, 10, 10), [0xee, 0, 0, 255]);
        let replacement = (*e).render().to_vec();
        assert!(jp_undo(e));
        assert_eq!(CStr::from_ptr(jp_label_text(e)), c"去海边 🐚");
        assert_eq!((*e).render(), first);
        assert!(jp_redo(e));
        assert_eq!(CStr::from_ptr(jp_label_text(e)), c"盖个章");
        assert_eq!((*e).render(), replacement);
        jp_free(e);
    }
}

#[test]
fn label_validation_and_mask_only_compatibility() {
    use super::ffi::*;
    unsafe {
        let data = [255; 4];
        let e = jp_new(data.as_ptr(), 1, 1, 1.);
        assert!(!e.is_null());
        let paste = |s, replace| jp_label(e, 0., 0., data.as_ptr(), 1, 1, 0, 2., s, replace);
        assert!(!paste(std::ptr::null(), false));
        assert!(!paste(c"".as_ptr(), false));
        assert!(!paste(c"\xff".as_ptr(), false));
        assert!(!paste(c"OK".as_ptr(), true));
        assert!(!jp_can_undo(e));
        jp_text(e, 0., 0., data.as_ptr(), 1, 1, 0, 2.);
        jp_select(e, 0);
        assert!(jp_label_text(e).is_null());
        assert_eq!(jp_count(e), 1);
        jp_begin(e, 7, 0., 0., 0, 2.);
        jp_end(e);
        jp_select(e, 1);
        assert!(!paste(c"OK".as_ptr(), true));
        assert_eq!(jp_count(e), 2);
        assert!(jp_label_text(e).is_null());
        jp_free(e);
    }
}

#[test]
fn selected_number_is_editable_with_undo_and_continuation() {
    use super::ffi::*;
    let mut e = white();
    mark(&mut e, Number, (25., 38.), (25., 38.), 0);
    let initial = e.render().to_vec();
    unsafe {
        assert_eq!(jp_number(&mut e), 0);
        jp_select(&mut e, 0);
        assert_eq!(jp_number(&mut e), 1);
        for invalid in [0, 1, 1000, u32::MAX] {
            jp_set_number(&mut e, invalid);
        }
        assert_eq!(e.undo.len(), 1);
        jp_set_number(&mut e, 109);
        assert_eq!(jp_number(&mut e), 109);
        assert_ne!(e.render(), initial);
        assert!(jp_undo(&mut e));
        assert_eq!(jp_number(&mut e), 1);
        assert_eq!(e.render(), initial);
        assert!(jp_redo(&mut e));
        assert_eq!(jp_number(&mut e), 109);
        mark(&mut e, Number, (55., 38.), (55., 38.), 0);
        jp_select(&mut e, 1);
        assert_eq!(jp_number(&mut e), 110);
        jp_set_number(&mut e, 999);
        assert_eq!(jp_number(&mut e), 999);
        mark(&mut e, Line, (1., 1.), (5., 5.), 0);
        jp_select(&mut e, 2);
        jp_set_number(&mut e, 20);
        assert_eq!(jp_number(&mut e), 0);
    }
}

#[test]
fn manual_number_start_survives_cancel_undo_and_redo() {
    use super::ffi::*;
    let mut e = white();
    unsafe {
        assert_eq!(jp_next_number(&mut e), 1);
        for i in [-7, 0, 1000] {
            jp_start_number(&mut e, i);
            assert_eq!(jp_next_number(&mut e), 1);
        }
        jp_start_number(&mut e, 20);
        assert!(!jp_can_undo(&mut e));
        jp_clear(&mut e);
        assert_eq!(jp_next_number(&mut e), 1);
        jp_start_number(&mut e, 20);
        mark(&mut e, Number, (16., 32.), (16., 32.), 0);
        assert_eq!(jp_next_number(&mut e), 21);
        jp_start_number(&mut e, 3);
        mark(&mut e, Line, (0., 0.), (100., 0.), 0);
        jp_begin(&mut e, 7, 32., 32., 0, 2.);
        jp_drag(&mut e, 35., 72.);
        jp_cancel(&mut e);
        assert_eq!(jp_next_number(&mut e), 3);
        assert_eq!(jp_count(&mut e), 2);
        for i in 3..=5 {
            let p = (20. * i as f32, 32.);
            mark(&mut e, Number, p, p, 0);
            assert_eq!(jp_number(&mut e), 0);
            jp_select(&mut e, i - 1);
            assert_eq!(jp_number(&mut e), i as u32);
            assert_eq!(jp_next_number(&mut e), i + 1);
        }
        for i in (3..=5).rev() {
            assert!(jp_undo(&mut e));
            assert_eq!(jp_next_number(&mut e), i);
        }
        for i in 3..=5 {
            assert!(jp_redo(&mut e));
            assert_eq!(jp_next_number(&mut e), i + 1);
        }
        jp_clear(&mut e);
        assert_eq!(jp_next_number(&mut e), 1);
        assert!(jp_undo(&mut e));
        assert_eq!(jp_next_number(&mut e), 6);
        assert!(jp_redo(&mut e));
        assert_eq!(jp_next_number(&mut e), 1);
    }
}

#[test]
fn number_edits_follow_chronology_across_reordering() {
    let mut e = white();
    for x in [20., 60., 100.] {
        mark(&mut e, Number, (x, 35.), (x, 35.), 0);
    }
    e.select(Some(2));
    e.reorder(0);
    e.select(Some(2));
    e.set_number(200);
    assert_eq!(e.next_number(), 4);
    e.start_number(32);
    e.set_number(201);
    assert_eq!(e.next_number(), 32);
    e.select(Some(0));
    e.set_number(8);
    assert_eq!(e.next_number(), 9);
    e.undo();
    assert_eq!(e.next_number(), 32);
    e.redo();
    assert_eq!(e.next_number(), 9);
    e.set_number(999);
    assert_eq!(e.next_number(), 999);
    e.set_number(1);
    assert_eq!(e.next_number(), 2);
    e.delete();
    assert_eq!(e.next_number(), 1);
    e.undo();
    assert_eq!(e.next_number(), 2);
    e.start_number(12);
    mark(&mut e, Number, (100., 70.), (100., 70.), 0);
    mark(&mut e, Erase, (100., 70.), (100., 70.), 0);
    assert_eq!(e.next_number(), 12);
}

#[test]
fn circle_picker_ignores_leaders_and_does_not_select() {
    use super::ffi::*;
    let mut e = white();
    mark(&mut e, Number, (20., 20.), (120., 20.), 0);
    mark(&mut e, Number, (23., 20.), (23., 20.), 0);
    mark(&mut e, Line, (0., 20.), (100., 20.), 0);
    e.select(Some(2));
    unsafe {
        assert_eq!(jp_number_at(&mut e, 20., 20.), 1);
        assert_eq!(jp_number_at(&mut e, 4., 20.), 0);
        assert_eq!(jp_number_at(&mut e, 80., 20.), -1);
        assert_eq!(jp_number_at(&mut e, 120., 20.), -1);
        assert_eq!(jp_number_at(&mut e, f32::NAN, 20.), -1);
        assert_eq!(jp_index(&mut e), 2);
        jp_select(&mut e, 0);
        jp_reorder(&mut e, 2);
        assert_eq!(jp_number_at(&mut e, 20., 20.), 2);
        jp_move(&mut e, 0., 50.);
        assert_eq!(jp_number_at(&mut e, 20., 20.), 0);
        assert_eq!(jp_number_at(&mut e, 20., 70.), 2);
    }
}

#[test]
fn pencil_selection_follows_smoothed_path_after_moving_and_undo() {
    let mut e = white();
    let samples = [(8., 12.), (35., 18.), (49., 10.), (61., 24.), (110., 18.)];
    e.begin(Pen, samples[0], 0, 2.);
    for p in &samples[1..] {
        e.drag(*p);
    }
    e.end();
    let path = jieping_ink::smooth_path(&samples);
    for &p in &path {
        assert_eq!(e.hit(p, 0.), Some(0));
    }
    e.select(Some(0));
    e.translate((0., 40.));
    for &(x, y) in &path {
        assert_eq!(e.hit((x, y), 0.), None);
        assert_eq!(e.hit((x, y + 40.), 0.), Some(0));
    }
    e.undo();
    for &p in &path {
        assert_eq!(e.hit(p, 0.), Some(0));
    }
}

// Deliberate high-frequency hand tremor. The straight ends keep the bounding box
// determined by the filtered centerline rather than the first and last samples.
fn jitter(y: f32) -> Vec<Pt> {
    (0..161)
        .map(|i| {
            let dy = if !(10..151).contains(&i) {
                0.
            } else if i % 2 == 0 {
                1.6
            } else {
                -1.6
            };
            (16. + i as f32 * 0.55, y + dy)
        })
        .collect()
}

fn begin_stroke(e: &mut Editor, points: &[Pt]) {
    e.begin(Pen, points[0], 0x445599, 0.5);
    for &p in &points[1..] {
        e.drag(p);
    }
}

#[test]
fn smoothing_is_global_clamped_lossless_and_live_during_drag() {
    let mut e = white();
    let first = jitter(24.);
    let second = jitter(66.);
    let check = |e: &mut Editor, level: u8, inputs: &[&[Pt]]| {
        let mut expected = e.source.clone();
        for points in inputs {
            jieping_ink::draw_with_smoothing(
                &mut expected,
                128,
                96,
                1.,
                1,
                points,
                0x445599,
                0.5,
                1.,
                0,
                false,
                level,
            );
        }
        assert_eq!(e.smoothing, level);
        assert!(e.render() == expected);
    };
    begin_stroke(&mut e, &first);
    e.end();
    check(&mut e, 50, &[&first]);
    let default = e.render().to_vec();
    unsafe {
        ffi::jp_smoothing(&mut e, i32::MIN);
    }
    check(&mut e, 0, &[&first]);
    let raw = e.render().to_vec();
    assert!(raw != default);
    unsafe {
        ffi::jp_smoothing(&mut e, i32::MAX);
    }
    check(&mut e, 100, &[&first]);
    assert!(e.render() != raw);
    begin_stroke(&mut e, &second);
    check(&mut e, 100, &[&first, &second]);
    for level in [0, 25, 50, 75, 100, 50] {
        e.set_smoothing(level);
        check(&mut e, level as u8, &[&first, &second]);
    }
    e.end();
    check(&mut e, 50, &[&first, &second]);
    assert_eq!(e.undo.len(), 2);
    assert_eq!(e.scene.layers[0].path, first);
    assert_eq!(e.scene.layers[1].path, second);
    e.undo();
    assert!(e.render() == default);
    e.set_smoothing(0);
    assert!(e.render() == raw);
    assert!(e.redo());
    check(&mut e, 0, &[&first, &second]);
}

#[test]
fn smoothing_refreshes_selection_move_eraser_and_restored_layers() {
    let mut e = white();
    let samples = jitter(24.);
    let (x, _) = samples[80];
    e.set_smoothing(0);
    begin_stroke(&mut e, &samples);
    e.end();
    e.select(Some(0));
    let raw_height = e.selection().unwrap().1[3];
    assert_eq!(e.hit((x, 25.6), 0.), Some(0));
    e.set_smoothing(100);
    let smoothed_height = e.selection().unwrap().1[3];
    assert!(smoothed_height < raw_height);
    assert_eq!(e.hit((x, 25.6), 0.), None);
    // Hit just beyond the smoothed stroke's grab tolerance and within the raw one's.
    let edge = (x, 31.2);
    mark(&mut e, Move, edge, edge, 0);
    assert_eq!(e.index(), None);
    e.set_smoothing(0);
    mark(&mut e, Move, edge, (x, edge.1 + 30.), 0);
    assert_eq!(e.index(), Some(0));
    assert_eq!(e.hit((x, 55.6), 0.), Some(0));
    e.set_smoothing(100);
    assert_eq!(e.hit((x, 55.6), 0.), None);
    e.undo();
    assert_eq!(e.hit((x, 25.6), 0.), None);
    assert_eq!(e.hit((x, 24.), 0.), Some(0));
    e.redo();
    let outside = (x, 60.2);
    mark(&mut e, Erase, outside, outside, 0);
    assert_eq!(e.count(), 1);
    e.set_smoothing(0);
    mark(&mut e, Erase, outside, outside, 0);
    assert_eq!(e.count(), 0);
    // Restore an old cached layer while the slider has changed off-canvas.
    e.set_smoothing(100);
    assert!(e.undo());
    assert_eq!(e.hit((x, 55.6), 0.), None);
    assert_eq!(e.hit((x, 54.), 0.), Some(0));
    e.select(Some(0));
    assert!((e.selection().unwrap().1[3] - smoothed_height).abs() < 0.001);
}

#[test]
fn smoothing_does_not_change_non_pencil_tools() {
    let mut e = white();
    for i in 2..=10 {
        mark(
            &mut e,
            Tool::try_from(i).unwrap(),
            (12., 8. * i as f32),
            (98., 60.),
            0x665599,
        );
    }
    let original = e.render().to_vec();
    e.set_smoothing(100);
    e.invalidate_from(0);
    assert!(e.render() == original);
    e.set_smoothing(0);
    e.invalidate_from(0);
    assert!(e.render() == original);
}
