//! Finding a way, in Rust: exactly the route Godot's `AStarGrid2D.get_id_path` gives, tie for tie, found
//! sooner. Used by movement.rs (`id_path`) and by the cores that search ahead (sim_move.gd `_pf_work`).
//!
//! Why: at the population cap 9 of every 10 ms of route finding went into searches for places that can't be
//! reached (one looks through the whole map, 12-16 ms on a 288 map, before it gives up). Here every
//! walkable tile carries the number of the area it belongs to (`Areas`), so such a search is known for what
//! it is beforehand: with no route wanted unless it arrives, the answer is "none" at once; with the nearest
//! spot wanted, the search stops as soon as every tile that could be that nearest spot has been looked at.
//!
//! `search` is Godot 4.8's core/math/a_star_grid_2d.cpp `_solve` for the grids the game makes (square cells,
//! region (0, 0, N, N), octile distances, DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES, no jumping, no weights): the
//! same order of neighbours, the same 32-bit sums, the same binary heap (core/templates/sort_array.h), so that
//! of several equally short routes it finds the same one. The GDScript sim goes on using Godot's, and both
//! must give the same game: change one of those settings in sim_map.gd and this file has to follow.
//! BD_ROUTE_CHECK=1 in the environment compares every route with Godot's (step_ref, path_qa: must print no FAIL).
//!
//! The route grids stay Godot's (`astar`, `side_grids`): what is kept here is a copy of each one's solid tiles,
//! made at the first search on it and kept up by sim_space.gd `_occupy` (`solid_set`). None of it is game
//! state: it is not in the checksum, a snapshot or a saved game, and dropping it (`drop_all`) changes nothing.
use godot::prelude::*;
use std::cell::RefCell;
use std::collections::HashMap;
use std::sync::{Mutex, RwLock};

/// A search that has taken up this many tiles asks whether its goal can be reached at all.
const DOUBT: u32 = 2000;
/// Two distances to the goal closer than this may come out either way round in 32-bit sums (a route is
/// under 2^17 tiles long, so the sums are good to 0.01).
const EPS: f32 = 0.05;

#[derive(Default)]
pub struct Routes {
    grids: RwLock<HashMap<i64, Grid>>,
}

struct Grid {
    n: i32,
    /// tiles per row with a solid one at either end; tile (x, y) is (y + 1) * w + x + 1
    w: i32,
    solid: Vec<bool>,
    areas: Mutex<Areas>,
}

/// Which walkable tiles are joined up (4 ways: a diagonal step needs both its sides free). Tiles opening
/// up join areas as they come; a tile closing may cut one in two, which is only counted (`closed`): two
/// different areas are never joined, two tiles of one area may be cut off from each other if closed > 0.
struct Areas {
    of: Vec<u32>,
    parent: Vec<u32>,
    closed: u32,
}

impl Areas {
    fn root(&self, mut a: u32) -> u32 {
        while self.parent[a as usize] != a {
            a = self.parent[a as usize];
        }
        a
    }
    fn at(&self, i: usize) -> u32 {
        self.root(self.of[i])
    }
    fn make(solid: &[bool], w: usize) -> Areas {
        let mut of = vec![u32::MAX; solid.len()];
        let mut parent = Vec::new();
        let mut todo: Vec<usize> = Vec::new();
        for i in 0..solid.len() {
            if solid[i] || of[i] != u32::MAX {
                continue;
            }
            let a = parent.len() as u32;
            parent.push(a);
            of[i] = a;
            todo.push(i);
            while let Some(j) = todo.pop() {
                for k in [j - w, j + 1, j + w, j - 1] {
                    if !solid[k] && of[k] == u32::MAX {
                        of[k] = a;
                        todo.push(k);
                    }
                }
            }
        }
        Areas { of, parent, closed: 0 }
    }
    fn opened(&mut self, solid: &[bool], w: usize, i: usize) {
        if self.of[i] == u32::MAX {
            self.of[i] = self.parent.len() as u32;
            self.parent.push(self.of[i]);
        }
        for k in [i - w, i + 1, i + w, i - 1] {
            if !solid[k] {
                let (a, b) = (self.at(i), self.at(k));
                self.parent[a.max(b) as usize] = a.min(b);
            }
        }
    }
}

#[derive(Clone, Copy, Default)]
struct Node {
    g: f32,
    prev: u32,
    open: u32,
    closed: u32,
}

#[derive(Clone, Copy)]
struct Item {
    f: f32,
    g: f32,
    i: u32,
}

/// SortPoints: a is worse than b
#[inline(always)]
fn worse(a: &Item, b: &Item) -> bool {
    if a.f > b.f {
        true
    } else if a.f < b.f {
        false
    } else {
        a.g < b.g
    }
}

/// SortArray::push_heap(0, hole, 0, v)
#[inline]
fn push_heap(h: &mut [Item], mut hole: usize, v: Item) {
    while hole > 0 {
        let parent = (hole - 1) / 2;
        if !worse(&h[parent], &v) {
            break;
        }
        h[hole] = h[parent];
        hole = parent;
    }
    h[hole] = v;
}

/// SortArray::pop_heap and the removal of the last place
#[inline]
fn pop_heap(h: &mut Vec<Item>) {
    let v = h.pop().unwrap();
    let len = h.len();
    if len == 0 {
        return;
    }
    let mut hole = 0;
    let mut child = 2;
    while child < len {
        if worse(&h[child], &h[child - 1]) {
            child -= 1;
        }
        h[hole] = h[child];
        hole = child;
        child = 2 * (child + 1);
    }
    if child == len {
        h[hole] = h[child - 1];
        hole = child - 1;
    }
    push_heap(h, hole, v);
}

/// heuristic_octile (real_t is 32 bits in Godot's own builds)
#[inline(always)]
fn octile(dx: i32, dy: i32) -> f32 {
    const F: f32 = (std::f64::consts::SQRT_2 - 1.0) as f32;
    let dx = dx.abs() as f32;
    let dy = dy.abs() as f32;
    if dx < dy {
        F * dx + dy
    } else {
        F * dy + dx
    }
}

/// A core's working notes, used again by its next search.
#[derive(Default)]
struct Notes {
    nodes: Vec<Node>,
    heap: Vec<Item>,
    pass: u32,
}

thread_local! {
    static NOTES: RefCell<Notes> = RefCell::default();
}

impl Grid {
    #[inline]
    fn inb(&self, t: Vector2i) -> bool {
        t.x >= 0 && t.y >= 0 && t.x < self.n && t.y < self.n
    }
    #[inline]
    fn idx(&self, t: Vector2i) -> usize {
        ((t.y + 1) * self.w + t.x + 1) as usize
    }

    fn set(&mut self, t: Vector2i, solid: bool) {
        if !self.inb(t) {
            return;
        }
        let i = self.idx(t);
        if self.solid[i] == solid {
            return;
        }
        self.solid[i] = solid;
        let ar = self.areas.get_mut().unwrap();
        if solid {
            ar.closed += 1;
        } else {
            ar.opened(&self.solid, self.w as usize, i);
        }
    }

    /// Can b certainly not be reached from a? With `sure`, the answer is exact both ways.
    fn apart(&self, a: usize, b: usize, sure: bool) -> bool {
        if self.solid[b] {
            return true;
        }
        let mut ar = self.areas.lock().unwrap();
        if ar.at(a) != ar.at(b) {
            return true;
        }
        if sure && ar.closed > 0 {
            *ar = Areas::make(&self.solid, self.w as usize);
            return ar.at(a) != ar.at(b);
        }
        false
    }

    /// The goal can't be reached from a: how near the nearest spot comes (+ EPS), and the tiles that near.
    fn nearest(&self, a: usize, goal: Vector2i) -> (f32, Vec<usize>) {
        let mut ar = self.areas.lock().unwrap();
        if ar.closed > 0 {
            *ar = Areas::make(&self.solid, self.w as usize);
        }
        let me = ar.at(a);
        let mut lim = f32::MAX;
        let mut out: Vec<(f32, usize)> = Vec::new();
        // (rings outwards from the goal; a tile r rings out is at least r away)
        for r in 0..self.n {
            if r as f32 > lim {
                break;
            }
            for y in (goal.y - r).max(0)..=(goal.y + r).min(self.n - 1) {
                let edge = (y - goal.y).abs() == r;
                let mut x = goal.x - r;
                while x <= goal.x + r {
                    let t = Vector2i::new(x, y);
                    if self.inb(t) {
                        let i = self.idx(t);
                        if !self.solid[i] && ar.at(i) == me {
                            let h = octile(goal.x - x, goal.y - y);
                            lim = lim.min(h + EPS);
                            if h <= lim {
                                out.push((h, i));
                            }
                        }
                    }
                    x += if edge { 1 } else { 2 * r };
                }
            }
        }
        (lim, out.into_iter().filter(|c| c.0 <= lim).map(|c| c.1).collect())
    }

    /// get_id_path(from, to, partial)
    fn search(&self, from: Vector2i, to: Vector2i, partial: bool) -> Vec<Vector2i> {
        if !self.inb(from) || !self.inb(to) {
            return Vec::new();
        }
        let (a, b) = (self.idx(from), self.idx(to));
        if self.solid[a] {
            return Vec::new();
        }
        if a == b {
            return vec![from];
        }
        let mut apart = self.apart(a, b, false);
        if apart && !partial {
            return Vec::new();
        }
        NOTES.with_borrow_mut(|no| {
            if no.nodes.len() != self.solid.len() || no.pass == u32::MAX {
                no.nodes.clear();
                no.nodes.resize(self.solid.len(), Node::default());
                no.pass = 0;
            }
            no.pass += 1;
            let pass = no.pass;
            let nodes = &mut no.nodes[..];
            let heap = &mut no.heap;
            let solid = &self.solid[..];
            let w = self.w;
            heap.clear();
            nodes[a].g = 0.0;
            heap.push(Item { f: octile(to.x - from.x, to.y - from.y), g: 0.0, i: a as u32 });
            let mut taken = 0u32;
            // (the tiles that may be the nearest spot: how near they are, how many haven't been looked at)
            let mut lim = -1.0f32;
            let mut left = 0usize;
            if apart {
                let (l, c) = self.nearest(a, to);
                (lim, left) = (l, c.len());
            }
            let mut best = (f32::MAX, f32::MAX, a);
            let mut end = usize::MAX;
            while let Some(&p) = heap.first() {
                let pi = p.i as usize;
                let abs_f = p.f - p.g;
                if best.0 > abs_f || (best.0 >= abs_f && best.1 > p.g) {
                    best = (abs_f, p.g, pi);
                }
                if pi == b {
                    end = b;
                    break;
                }
                let (px, py) = (p.i as i32 % w - 1, p.i as i32 / w - 1);
                if apart && octile(to.x - px, to.y - py) <= lim {
                    left -= 1;
                    if left == 0 {
                        break;
                    }
                }
                pop_heap(heap);
                nodes[pi].closed = pass;
                taken += 1;
                if taken == DOUBT && !apart && self.apart(a, b, true) {
                    if !partial {
                        return Vec::new();
                    }
                    apart = true;
                    let (l, c) = self.nearest(a, to);
                    lim = l;
                    left = c.iter().filter(|&&i| nodes[i].closed != pass).count();
                    if left == 0 {
                        break;
                    }
                }
                let wu = w as usize;
                let (t, r, d, l) = (!solid[pi - wu], !solid[pi + 1], !solid[pi + wu], !solid[pi - 1]);
                let nbors = [
                    (t, 0, -1),
                    (r, 1, 0),
                    (d, 0, 1),
                    (l, -1, 0),
                    (l && t && !solid[pi - wu - 1], -1, -1),
                    (t && r && !solid[pi - wu + 1], 1, -1),
                    (r && d && !solid[pi + wu + 1], 1, 1),
                    (d && l && !solid[pi + wu - 1], -1, 1),
                ];
                for (k, &(ok, dx, dy)) in nbors.iter().enumerate() {
                    if !ok {
                        continue;
                    }
                    let i = (p.i as i32 + dy * w + dx) as usize;
                    let nd = &mut nodes[i];
                    if nd.closed == pass {
                        continue;
                    }
                    let g = p.g + if k < 4 { 1.0 } else { octile(1, 1) };
                    let new = nd.open != pass;
                    if new {
                        nd.open = pass;
                    } else if g >= nd.g {
                        continue;
                    }
                    nd.prev = p.i;
                    nd.g = g;
                    let it = Item { f: g + octile(to.x - px - dx, to.y - py - dy), g, i: i as u32 };
                    let hole = if new {
                        heap.push(it);
                        heap.len() - 1
                    } else {
                        heap.iter().position(|q| q.i == it.i).unwrap()
                    };
                    push_heap(heap, hole, it);
                }
            }
            if end == usize::MAX {
                if !partial {
                    return Vec::new();
                }
                end = best.2;
            }
            let mut path = Vec::with_capacity(32);
            loop {
                path.push(Vector2i::new(end as i32 % w - 1, end as i32 / w - 1));
                if end == a {
                    break;
                }
                end = nodes[end].prev as usize;
            }
            path.reverse();
            path
        })
    }
}

fn grid_id(grid: &Variant) -> i64 {
    grid.to::<Gd<Object>>().instance_id().to_i64()
}

fn godot_path(grid: &Variant, from: Vector2i, to: Vector2i, partial: bool) -> Variant {
    grid.call(crate::sn!("get_id_path"), &[from.to_variant(), to.to_variant(), partial.to_variant()])
}

/// BD_ROUTE_CHECK=1
fn checking() -> bool {
    static C: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *C.get_or_init(|| std::env::var("BD_ROUTE_CHECK").is_ok_and(|v| v == "1"))
}

/// (BD_ROUTE_CHECK, on the sim's own thread only: a Godot grid can't be searched by two at once) Is p what
/// Godot finds? Says how many were compared now and then.
pub fn check(grid: &Variant, from: Vector2i, to: Vector2i, partial: bool, p: &Variant) {
    use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
    static SEEN: AtomicU64 = AtomicU64::new(0);
    static SHORT: AtomicU64 = AtomicU64::new(0);
    if !checking() {
        return;
    }
    let want = godot_path(grid, from, to, partial);
    if want != *p {
        godot_error!("FAIL: BD_ROUTE_CHECK: {from} -> {to} (partial {partial}): {p}, Godot {want}");
    }
    let got = want.to::<AnyArray>();
    if got.is_empty() || got.at(got.len() - 1) != to.to_variant() {
        SHORT.fetch_add(1, Relaxed);
    }
    let n = SEEN.fetch_add(1, Relaxed) + 1;
    if n % 1000 == 0 {
        godot_print!("BD_ROUTE_CHECK: {n} routes compared with Godot's ({} of them out of reach)", SHORT.load(Relaxed));
    }
}

impl Routes {
    /// `grid.get_id_path(from, to, partial)`. On any thread, several at once.
    pub fn find(&self, grid: &Variant, from: Vector2i, to: Vector2i, partial: bool) -> Variant {
        let id = grid_id(grid);
        let known = self.grids.read().unwrap().contains_key(&id);
        if !known && !self.copy(grid, id) {
            return godot_path(grid, from, to, partial);
        }
        let p = {
            let gs = self.grids.read().unwrap();
            gs[&id].search(from, to, partial)
        };
        p.into_iter().collect::<Array<Vector2i>>().to_variant()
    }

    /// The solid tiles of a grid seen for the first time. False: not a grid `search` is right for.
    fn copy(&self, grid: &Variant, id: i64) -> bool {
        let g = grid.to::<Gd<Object>>();
        let region = g.get("region").to::<Rect2i>();
        let n = region.size.x;
        if region.position != Vector2i::ZERO
            || region.size.y != n
            || n <= 0
            || g.get("diagonal_mode").to::<i64>() != 3
            || g.get("default_compute_heuristic").to::<i64>() != 2
            || g.get("default_estimate_heuristic").to::<i64>() != 2
            || g.get("jumping_enabled").to::<bool>()
        {
            return false;
        }
        let w = n + 2;
        let mut solid = vec![true; (w * w) as usize];
        for y in 0..n {
            for x in 0..n {
                solid[((y + 1) * w + x + 1) as usize] = crate::space::solid(grid, Vector2i::new(x, y));
            }
        }
        let areas = Mutex::new(Areas::make(&solid, w as usize));
        self.grids.write().unwrap().entry(id).or_insert(Grid { n, w, solid, areas });
        true
    }

    /// `grid.set_point_solid(t, solid)` was called.
    pub fn set(&self, grid: &Variant, t: Vector2i, solid: bool) {
        if let Some(g) = self.grids.write().unwrap().get_mut(&grid_id(grid)) {
            g.set(t, solid);
        }
    }

    pub fn drop_all(&self) {
        self.grids.write().unwrap().clear();
    }
}
