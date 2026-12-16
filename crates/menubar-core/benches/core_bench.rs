//! Micro-benchmark for menubar-core with exact heap allocation tracking.
//! Run with: `cargo bench -p menubar-core --locked`

use std::alloc::{GlobalAlloc, Layout, System};
use std::hint::black_box;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Instant;

use menubar_core::{Divider, MODIFIERS, Shortcut, Shortcuts};

struct CountingAlloc;

static ALLOC_COUNT: AtomicUsize = AtomicUsize::new(0);
static ALLOC_BYTES: AtomicUsize = AtomicUsize::new(0);

unsafe impl GlobalAlloc for CountingAlloc {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOC_COUNT.fetch_add(1, Ordering::Relaxed);
        ALLOC_BYTES.fetch_add(layout.size(), Ordering::Relaxed);
        unsafe { System.alloc(layout) }
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }

    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOC_COUNT.fetch_add(1, Ordering::Relaxed);
        ALLOC_BYTES.fetch_add(new_size, Ordering::Relaxed);
        unsafe { System.realloc(ptr, layout, new_size) }
    }
}

#[global_allocator]
static GLOBAL: CountingAlloc = CountingAlloc;

fn bench<F: FnMut()>(name: &str, iters: usize, mut f: F) {
    for _ in 0..(iters / 10).max(1_000) {
        f();
    }
    ALLOC_COUNT.store(0, Ordering::SeqCst);
    ALLOC_BYTES.store(0, Ordering::SeqCst);
    let start = Instant::now();
    for _ in 0..iters {
        f();
    }
    let elapsed = start.elapsed();
    let allocs = ALLOC_COUNT.load(Ordering::SeqCst);
    let bytes = ALLOC_BYTES.load(Ordering::SeqCst);
    let ns_per_op = elapsed.as_nanos() as f64 / iters as f64;
    let allocs_per_op = allocs as f64 / iters as f64;
    let bytes_per_op = bytes as f64 / iters as f64;
    println!(
        "{name:<36} | {ns_per_op:9.2} ns/op | {allocs_per_op:6.2} allocs/op | {bytes_per_op:7.2} B/op"
    );
}

fn main() {
    println!(
        "Layout: Shortcut={}B, Option<Shortcut>={}B, Shortcuts={}B, Divider={}B",
        std::mem::size_of::<Shortcut>(),
        std::mem::size_of::<Option<Shortcut>>(),
        std::mem::size_of::<Shortcuts>(),
        std::mem::size_of::<Divider>(),
    );

    let all_shortcuts: Vec<Shortcut> = (0..MODIFIERS.len())
        .flat_map(|m| ('A'..='Z').map(move |c| Shortcut::new(m, c).unwrap()))
        .collect();
    let all_saved: Vec<&'static str> = all_shortcuts.iter().map(|s| s.value_str()).collect();
    let invalid_inputs = [
        "",
        "M",
        "Cmd+M",
        "Ctrl+Alt+MediaPlayPause",
        "Ctrl+Cmd+AA",
        "Ctrl+Cmd+1",
        "Ctrl+Cmd+",
        "Ctrl+Alt+Cmd+m",
    ];

    bench("Shortcut::from_saved (156 valid)", 50_000, || {
        for &s in &all_saved {
            black_box(Shortcut::from_saved(black_box(s)));
        }
    });

    bench("Shortcut::from_saved (8 invalid)", 200_000, || {
        for s in invalid_inputs {
            black_box(Shortcut::from_saved(black_box(s)));
        }
    });

    bench("Shortcut::value_str (156 all)", 100_000, || {
        for &s in &all_shortcuts {
            black_box(black_box(s).value_str());
        }
    });

    bench("Shortcut::label_str (156 all)", 100_000, || {
        for &s in &all_shortcuts {
            black_box(black_box(s).label_str());
        }
    });

    bench("Shortcut::value (156 all)", 50_000, || {
        for &s in &all_shortcuts {
            black_box(black_box(s).value());
        }
    });

    bench("Shortcut::label (156 all)", 50_000, || {
        for &s in &all_shortcuts {
            black_box(black_box(s).label());
        }
    });

    bench("Shortcut::new + indices (156 all)", 100_000, || {
        for m in 0..MODIFIERS.len() {
            for c in 'A'..='Z' {
                let s = Shortcut::new(black_box(m), black_box(c)).unwrap();
                black_box(s.indices());
            }
        }
    });

    let mut keys = Shortcuts::default();
    let s1 = Shortcut::default();
    let s2 = Shortcut::new(1, 'K').unwrap();
    bench("Shortcuts::change (alternating)", 2_000_000, || {
        let _ = black_box(keys.change(black_box(s1), |_| Ok::<_, ()>(())));
        let _ = black_box(keys.change(black_box(s2), |_| Ok::<_, ()>(())));
    });

    let mut div = Divider::default();
    bench("Divider::toggle (x2)", 5_000_000, || {
        div = black_box(div).toggle();
        div = black_box(div).toggle();
        black_box(div);
    });
}
