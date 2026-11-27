/*
Optimized `MD5` hash algorithm.

	Original unoptimized implementation:
    	Copyright 2021 zhibog
    	Made available under Odin's license.

    	List of contributors:
        	zhibog, dotbmp:  Initial implementation.

    Optimization: Clause Sonnet 5.5

*/

package md5

import "base:intrinsics"
import "core:crypto"
import "core:math/bits"

// DIGEST_SIZE is the MD5 digest size in bytes.
DIGEST_SIZE :: 16

// BLOCK_SIZE is the MD5 block size in bytes.
BLOCK_SIZE :: 64

// Context is a MD5 instance.
Context :: struct {
	data:    [BLOCK_SIZE]byte,
	state:   [4]u32,
	bitlen:  u64,
	datalen: u32,

	is_initialized: bool,
}

// init initializes a Context.
init :: proc(ctx: ^Context) {
	ctx.state[0] = 0x67452301
	ctx.state[1] = 0xefcdab89
	ctx.state[2] = 0x98badcfe
	ctx.state[3] = 0x10325476

	ctx.bitlen = 0
	ctx.datalen = 0

	ctx.is_initialized = true
}

// update adds more data to the Context.
update :: proc(ctx: ^Context, data: []byte) {
	ensure(ctx.is_initialized)

	data := data

	// 1. If a partial block is buffered, top it up first.
	if ctx.datalen > 0 {
		n := min(len(data), BLOCK_SIZE - int(ctx.datalen))
		copy(ctx.data[ctx.datalen:], data[:n])
		ctx.datalen += u32(n)
		data = data[n:]

		if ctx.datalen < BLOCK_SIZE {
			return // Still not a full block, nothing more to do.
		}
		transform(ctx, ctx.data[:])
		ctx.bitlen += BLOCK_SIZE * 8
		ctx.datalen = 0
	}

	// 2. Hash all whole blocks directly from the caller's slice
	//    (no copy into ctx.data, one call for all of them).
	if nblocks := len(data) / BLOCK_SIZE; nblocks > 0 {
		transform(ctx, data[:nblocks * BLOCK_SIZE])
		ctx.bitlen += u64(nblocks) * BLOCK_SIZE * 8
		data = data[nblocks * BLOCK_SIZE:]
	}

	// 3. Buffer the (< 64 byte) tail for the next update/final.
	if len(data) > 0 {
		copy(ctx.data[:], data)
		ctx.datalen = u32(len(data))
	}
}

// final finalizes the Context, writes the digest to hash, and calls
// reset on the Context.
//
// If and only if (⟺) finalize_clone is set, final will work on a copy of the Context,
// which is useful for for calculating rolling digests.
final :: proc(ctx: ^Context, hash: []byte, finalize_clone: bool = false) {
	ensure(ctx.is_initialized)
	ensure(len(hash) >= DIGEST_SIZE, "crypto/md5: invalid destination digest size")

	ctx := ctx
	if finalize_clone {
		tmp_ctx: Context
		clone(&tmp_ctx, ctx)
		ctx = &tmp_ctx
	}
	defer(reset(ctx))

	i := int(ctx.datalen)

	// Append the 0x80 terminator, then zero-pad up to byte 56 (leaving
	// 8 bytes for the length).  If there is no room, finish this block
	// first and pad a second one.
	ctx.data[i] = 0x80
	i += 1
	if i > 56 {
		intrinsics.mem_zero(raw_data(ctx.data[i:]), BLOCK_SIZE - i)
		transform(ctx, ctx.data[:])
		i = 0
	}
	intrinsics.mem_zero(raw_data(ctx.data[i:]), 56 - i)

	ctx.bitlen += u64(ctx.datalen) * 8
	put_u64le(ctx.data[56:], ctx.bitlen)
	transform(ctx, ctx.data[:])

	for j in 0..<4 {
		put_u32le(hash[j * 4:], ctx.state[j])
	}
}

// clone clones the Context other into ctx.
clone :: proc(ctx, other: ^$T) {
	ctx^ = other^
}

// reset sanitizes the Context.  The Context must be re-initialized to
// be used again.
reset :: proc(ctx: ^$T) {
	if !ctx.is_initialized {
		return
	}

	crypto.zero_explicit(ctx, size_of(ctx^))
}

/*
    MD5 implementation
*/

// Little-endian load/store helpers.  On a little-endian CPU such as x86_64
// these compile down to a single `mov`; `unaligned_*` tells the compiler the
// address may not be 4/8-byte aligned, which is true for arbitrary user slices.
@(private)
get_u32le :: #force_inline proc "contextless" (p: [^]u32, i: int) -> u32 {
	v := intrinsics.unaligned_load(&p[i])
	when ODIN_ENDIAN == .Big {
		v = bits.byte_swap(v)
	}
	return v
}

@(private)
put_u32le :: #force_inline proc "contextless" (dst: []byte, v: u32) {
	v := v
	when ODIN_ENDIAN == .Big {
		v = bits.byte_swap(v)
	}
	intrinsics.unaligned_store((^u32)(raw_data(dst)), v)
}

@(private)
put_u64le :: #force_inline proc "contextless" (dst: []byte, v: u64) {
	v := v
	when ODIN_ENDIAN == .Big {
		v = bits.byte_swap(v)
	}
	intrinsics.unaligned_store((^u64)(raw_data(dst)), v)
}

/*
    The four MD5 round functions (F, G, H, I from the RFC) are inlined into the
    step procedures below.

    MD5 is a long chain of steps where every step needs the result of the one
    before it (the new `b`), so the speed limit is how many operations sit on
    that chain.  Two things keep it short:

    1. `x` is "message word + round constant", worked out by the caller.  It
       does not depend on the previous step, so the CPU computes it early and
       only  boolean-fn -> add -> rotate -> add  stays on the chain.

    2. The boolean functions use forms with fewer operations / a shorter chain:
         F = (b & c) | (~b & d)  ==  d ~ (b & (c ~ d))
         G = (b & d) | (c & ~d)  ==  (b & d) + (c & ~d)
       In G the two halves never have a 1 in the same bit, so `+` gives the same
       result as `|`.  Adding them separately lets `a + x + (c & ~d)` be
       computed before `b` is known; only `b & d` waits for the previous step.
*/

@(private)
FF :: #force_inline proc "contextless" (a, b, c, d, x: u32, s: int) -> u32 {
	return b + bits.rotate_left32((a + x) + (d ~ (b & (c ~ d))), s)
}

@(private)
GG :: #force_inline proc "contextless" (a, b, c, d, x: u32, s: int) -> u32 {
	return b + bits.rotate_left32(((a + x) + (c & ~d)) + (b & d), s)
}

@(private)
HH :: #force_inline proc "contextless" (a, b, c, d, x: u32, s: int) -> u32 {
	return b + bits.rotate_left32((a + x) + (b ~ c ~ d), s)
}

@(private)
II :: #force_inline proc "contextless" (a, b, c, d, x: u32, s: int) -> u32 {
	return b + bits.rotate_left32((a + x) + (c ~ (b | ~d)), s)
}

// transform hashes every whole 64-byte block in `data` (len(data) must be a
// multiple of BLOCK_SIZE).  The state lives in local variables (CPU registers)
// for the whole call and is written back to ctx only once at the end.
@(private)
transform :: proc "contextless" (ctx: ^Context, data: []byte) {
	a0, b0, c0, d0 := ctx.state[0], ctx.state[1], ctx.state[2], ctx.state[3]

	p := raw_data(data)
	for n := len(data) / BLOCK_SIZE; n > 0; n -= 1 {
		w := ([^]u32)(p) // the block as 16 little-endian words, read in place

		a, b, c, d := a0, b0, c0, d0

		a = FF(a, b, c, d, get_u32le(w, 0) + 0xd76aa478, 7)
		d = FF(d, a, b, c, get_u32le(w, 1) + 0xe8c7b756, 12)
		c = FF(c, d, a, b, get_u32le(w, 2) + 0x242070db, 17)
		b = FF(b, c, d, a, get_u32le(w, 3) + 0xc1bdceee, 22)
		a = FF(a, b, c, d, get_u32le(w, 4) + 0xf57c0faf, 7)
		d = FF(d, a, b, c, get_u32le(w, 5) + 0x4787c62a, 12)
		c = FF(c, d, a, b, get_u32le(w, 6) + 0xa8304613, 17)
		b = FF(b, c, d, a, get_u32le(w, 7) + 0xfd469501, 22)
		a = FF(a, b, c, d, get_u32le(w, 8) + 0x698098d8, 7)
		d = FF(d, a, b, c, get_u32le(w, 9) + 0x8b44f7af, 12)
		c = FF(c, d, a, b, get_u32le(w, 10) + 0xffff5bb1, 17)
		b = FF(b, c, d, a, get_u32le(w, 11) + 0x895cd7be, 22)
		a = FF(a, b, c, d, get_u32le(w, 12) + 0x6b901122, 7)
		d = FF(d, a, b, c, get_u32le(w, 13) + 0xfd987193, 12)
		c = FF(c, d, a, b, get_u32le(w, 14) + 0xa679438e, 17)
		b = FF(b, c, d, a, get_u32le(w, 15) + 0x49b40821, 22)

		a = GG(a, b, c, d, get_u32le(w, 1) + 0xf61e2562, 5)
		d = GG(d, a, b, c, get_u32le(w, 6) + 0xc040b340, 9)
		c = GG(c, d, a, b, get_u32le(w, 11) + 0x265e5a51, 14)
		b = GG(b, c, d, a, get_u32le(w, 0) + 0xe9b6c7aa, 20)
		a = GG(a, b, c, d, get_u32le(w, 5) + 0xd62f105d, 5)
		d = GG(d, a, b, c, get_u32le(w, 10) + 0x02441453, 9)
		c = GG(c, d, a, b, get_u32le(w, 15) + 0xd8a1e681, 14)
		b = GG(b, c, d, a, get_u32le(w, 4) + 0xe7d3fbc8, 20)
		a = GG(a, b, c, d, get_u32le(w, 9) + 0x21e1cde6, 5)
		d = GG(d, a, b, c, get_u32le(w, 14) + 0xc33707d6, 9)
		c = GG(c, d, a, b, get_u32le(w, 3) + 0xf4d50d87, 14)
		b = GG(b, c, d, a, get_u32le(w, 8) + 0x455a14ed, 20)
		a = GG(a, b, c, d, get_u32le(w, 13) + 0xa9e3e905, 5)
		d = GG(d, a, b, c, get_u32le(w, 2) + 0xfcefa3f8, 9)
		c = GG(c, d, a, b, get_u32le(w, 7) + 0x676f02d9, 14)
		b = GG(b, c, d, a, get_u32le(w, 12) + 0x8d2a4c8a, 20)

		a = HH(a, b, c, d, get_u32le(w, 5) + 0xfffa3942, 4)
		d = HH(d, a, b, c, get_u32le(w, 8) + 0x8771f681, 11)
		c = HH(c, d, a, b, get_u32le(w, 11) + 0x6d9d6122, 16)
		b = HH(b, c, d, a, get_u32le(w, 14) + 0xfde5380c, 23)
		a = HH(a, b, c, d, get_u32le(w, 1) + 0xa4beea44, 4)
		d = HH(d, a, b, c, get_u32le(w, 4) + 0x4bdecfa9, 11)
		c = HH(c, d, a, b, get_u32le(w, 7) + 0xf6bb4b60, 16)
		b = HH(b, c, d, a, get_u32le(w, 10) + 0xbebfbc70, 23)
		a = HH(a, b, c, d, get_u32le(w, 13) + 0x289b7ec6, 4)
		d = HH(d, a, b, c, get_u32le(w, 0) + 0xeaa127fa, 11)
		c = HH(c, d, a, b, get_u32le(w, 3) + 0xd4ef3085, 16)
		b = HH(b, c, d, a, get_u32le(w, 6) + 0x04881d05, 23)
		a = HH(a, b, c, d, get_u32le(w, 9) + 0xd9d4d039, 4)
		d = HH(d, a, b, c, get_u32le(w, 12) + 0xe6db99e5, 11)
		c = HH(c, d, a, b, get_u32le(w, 15) + 0x1fa27cf8, 16)
		b = HH(b, c, d, a, get_u32le(w, 2) + 0xc4ac5665, 23)

		a = II(a, b, c, d, get_u32le(w, 0) + 0xf4292244, 6)
		d = II(d, a, b, c, get_u32le(w, 7) + 0x432aff97, 10)
		c = II(c, d, a, b, get_u32le(w, 14) + 0xab9423a7, 15)
		b = II(b, c, d, a, get_u32le(w, 5) + 0xfc93a039, 21)
		a = II(a, b, c, d, get_u32le(w, 12) + 0x655b59c3, 6)
		d = II(d, a, b, c, get_u32le(w, 3) + 0x8f0ccc92, 10)
		c = II(c, d, a, b, get_u32le(w, 10) + 0xffeff47d, 15)
		b = II(b, c, d, a, get_u32le(w, 1) + 0x85845dd1, 21)
		a = II(a, b, c, d, get_u32le(w, 8) + 0x6fa87e4f, 6)
		d = II(d, a, b, c, get_u32le(w, 15) + 0xfe2ce6e0, 10)
		c = II(c, d, a, b, get_u32le(w, 6) + 0xa3014314, 15)
		b = II(b, c, d, a, get_u32le(w, 13) + 0x4e0811a1, 21)
		a = II(a, b, c, d, get_u32le(w, 4) + 0xf7537e82, 6)
		d = II(d, a, b, c, get_u32le(w, 11) + 0xbd3af235, 10)
		c = II(c, d, a, b, get_u32le(w, 2) + 0x2ad7d2bb, 15)
		b = II(b, c, d, a, get_u32le(w, 9) + 0xeb86d391, 21)

		a0 += a
		b0 += b
		c0 += c
		d0 += d

		p = p[BLOCK_SIZE:]
	}

	ctx.state[0], ctx.state[1], ctx.state[2], ctx.state[3] = a0, b0, c0, d0
}
