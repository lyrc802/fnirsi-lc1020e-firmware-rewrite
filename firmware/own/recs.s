@ Added by lyrc802 (2026), with Claude: not in zombu4's original; same license; see README.md.
@ recs.s - the sweep record pool of the on-meter calibration (B1): every reading the amplitude sweep
@ keeps, 12 bytes each, in 26 flash pages. Part of the FNIRSI LC1020E firmware rewrite (Thumb-2
@ assembly). Notes: ~/projects/lc1020e/notes/on-meter-calibration-storage.md.
@
@ Pages (own.inc REC_*): page n < 8 at AMP_BASE + n x 2 KiB, n >= 8 at SPARE_BASE + (n - 8) x 2 KiB
@ (the 18 spare pages after our program). The OCAL slots are not in the pool (1.02.70: a stale
@ PG_OCAL had offered the active slot's first page, the gate refused it: "Flash write failed").
@ Page header (slot 0): word 0 REC_MAGIC (programmed last), word 1 the run sequence, word 2 part |
@ page index << 4 | copy number << 8; +0x7F8 ~word 1, +0x7FC ~word 2. A page counts only with all
@ five. Slots 1..169: records.
@ A copy = one resistor's records (part 0..14), in pages of index 0, 1, .. with one copy number; it
@ counts (wins) when complete: the last record of its last page is a complete end record. Per part
@ the complete copy with the highest copy number of the run in force (the highest sequence) wins;
@ a redo writes a new copy and the old one stays until the new one is complete (unless its pages
@ are needed: pool_free takes them last). Start over: sequence + 1 (the old run then counts as free).
@ A power loss leaves at most an incomplete copy (free again).
@ Records, 3 words X0 X1 X2 (an empty slot reads X0 = 0xFFFFFFFF), decoded to the 16-byte form of
@ amp.s (w0..w3):
@   point (X0 bits 16..17 = phase 0..2): X0 = cell | fi << 8 | ladder << 12 | phase << 16 | A_V2
@     << 18 | m[24..25] << 30, X1 = A_I2 | m[4..23] << 12, X2 = re28 | m[0..3] << 28. A_V2, A_I2 =
@     w1 >> 3 and w1 >> 19 (12 bits: A x 2, amp.s writes w1 = A_V2 << 3 | A_I2 << 19). re28 =
@     bits(re) - (120 << 23): re > 0 with exponent 120..151 (exact). m = im relative to re, 26 bits:
@     sign << 25 | d << 20 | mantissa20, d = exp(im) - exp(re) + 26 in 1..31 (0: im = 0, below
@     re x 2^-25), the mantissa rounded to 20 bits (<= 0.5 ppm of im). Outside: not stored.
@   special (end F0, factory F1): two slots. A: X0 = byte 0 | byte 2 << 8 | 3 << 16 | byte 3
@     << 18, X1 = w1, X2 = w2; B: X0 = w3, X1 = 0, X2 = 0 (programmed last: 0 = complete).
@   Byte 1 (the part) is the page's. A record never crosses a page.
@ Readers: pool_scan (the table), then pool_first / pool_read with a cursor (a slot address; 0 = end):
@ the winning copies part by part, each in its order.
@
@ Never-brick: every erase and program goes through save.s flash_erase_page / flash_word inside
@ the gate flash_amp_gate opens (AMP area, spare pages, the inactive OCAL slot); every function
@ here that opens it closes it before it returns. Flash addresses here: AMP_BASE, SPARE_BASE and
@ the pages they give (check_never_brick A7). RAM written: OWN_REC only. Calling convention: AAPCS.

	.syntax unified
	.arch armv7e-m
	.thumb

	.include "own/own.inc"

	.equ	REC_END_TAG,	0xF0

	.section .text.own.recs,"ax",%progbits
	.p2align 2

@ ----------------------------------------------------------------------------
@ pool_pg - r0 = pool page -> r0 = its base. Changes r0, r1.
@ pool_apg - r0 = an address inside a pool page -> r0 = the page. Changes r0, r1.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	pool_pg, %function
pool_pg:
	cmp	r0, #REC_NAMP
	bhs	1f
	ldr	r1, =AMP_BASE
	add	r0, r1, r0, lsl #11
	bx	lr
1:	subs	r0, r0, #REC_NAMP
	ldr	r1, =SPARE_BASE
	add	r0, r1, r0, lsl #11
	bx	lr

	.thumb_func
	.type	pool_apg, %function
pool_apg:
	ldr	r1, =AMP_BASE
	cmp	r0, r1
	bhs	1f
	ldr	r1, =SPARE_BASE
	subs	r0, r0, r1
	lsrs	r0, r0, #11
	adds	r0, r0, #REC_NAMP
	bx	lr
1:	subs	r0, r0, r1
	lsrs	r0, r0, #11
	bx	lr

@ ----------------------------------------------------------------------------
@ pool_hdr - r0 = pool page -> r0 = 1 with r1 = its run sequence, r2 = header word 2 when the
@   header counts, else r0 = 0. Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	pool_hdr, %function
pool_hdr:
	push	{lr}
	bl	pool_pg
	ldr	r3, [r0]
	ldr	r12, =REC_MAGIC
	cmp	r3, r12
	bne	9f
	ldr	r1, [r0, #4]
	ldr	r2, [r0, #8]
	cbz	r1, 9f			@ sequence 0 is never written
	add	r0, r0, #REC_HCHK
	ldr	r3, [r0]
	mvns	r3, r3
	cmp	r3, r1
	bne	9f
	ldr	r3, [r0, #4]
	mvns	r3, r3
	cmp	r3, r2
	bne	9f
	ubfx	r3, r2, #0, #4
	cmp	r3, #REC_NPART
	bhs	9f
	ubfx	r3, r2, #4, #4
	cmp	r3, #REC_NIDX
	bhs	9f
	movs	r0, #1
	pop	{pc}
9:	movs	r0, #0
	pop	{pc}

@ ----------------------------------------------------------------------------
@ pool_lastend - r0 = page base -> r0 = 1 when the page's last record is a complete end record.
@   Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	pool_lastend, %function
pool_lastend:
	adds	r1, r0, #12		@ slot 1
	add	r2, r0, #REC_HCHK	@ r2 = end of the slots
	movs	r3, #0			@ r3 = the last record (0 none)
1:	cmp	r1, r2
	bhs	3f
	ldr	r12, [r1]
	adds	r0, r12, #1
	beq	3f			@ empty
	mov	r3, r1
	ubfx	r0, r12, #16, #2
	cmp	r0, #3
	ite	eq
	addeq	r1, r1, #24		@ a special: two slots
	addne	r1, r1, #12
	b	1b
3:	cbz	r3, 8f
	adds	r0, r3, #24
	cmp	r0, r2
	bhi	8f			@ slot B outside the page
	ldr	r12, [r3]
	ubfx	r0, r12, #16, #2
	cmp	r0, #3
	bne	8f
	ubfx	r0, r12, #18, #8
	cmp	r0, #REC_END_TAG
	bne	8f
	ldr	r0, [r3, #20]		@ slot B word 2: 0 when complete
	cbnz	r0, 8f
	movs	r0, #1
	bx	lr
8:	movs	r0, #0
	bx	lr

@ ----------------------------------------------------------------------------
@ pool_findx - r0 = header word 2 wanted, r8 = bit page: a page of the run, r11 = the pages' word
@   2 -> r0 = the page holding it, or REC_NPG. Changes r1, r2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	pool_findx, %function
pool_findx:
	movs	r1, #0
1:	lsr	r2, r8, r1
	tst	r2, #1
	beq	2f
	ldr	r2, [r11, r1, lsl #2]
	cmp	r2, r0
	beq	3f
2:	adds	r1, r1, #1
	cmp	r1, #REC_NPG
	blo	1b
3:	mov	r0, r1
	bx	lr

@ ----------------------------------------------------------------------------
@ pool_scan - the table from the flash: RC_SEQ (0: no run), RC_GEN, RC_OWN, RC_FIN. Returns r0 =
@   RC_SEQ. RC_BUSY / RC_WP untouched. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.global	pool_scan
	.thumb_func
	.type	pool_scan, %function
pool_scan:
	push	{r4, r5, r6, r7, r8, r9, r10, r11, lr}
	sub	sp, sp, #4 * REC_NPG
	mov	r11, sp			@ r11 = header word 2 per page
	ldr	r4, =OWN_REC
	movs	r5, #0			@ page
	movs	r6, #0			@ highest sequence
	movs	r7, #0			@ highest copy number
1:	mov	r0, r5
	bl	pool_hdr
	cbz	r0, 2f
	cmp	r1, r6
	it	hi
	movhi	r6, r1
	cmp	r7, r2, lsr #8
	it	lo
	lsrlo	r7, r2, #8
2:	adds	r5, r5, #1
	cmp	r5, #REC_NPG
	blo	1b
	str	r6, [r4, #RC_SEQ]
	str	r7, [r4, #RC_GEN]
	movs	r8, #0			@ r8 = bit page: of the run
	movs	r9, #0			@ r9 = bit page: of the run, last record a complete end
	movs	r5, #0
3:	mov	r0, r5
	bl	pool_hdr
	cbz	r0, 4f
	cmp	r1, r6
	bne	4f
	str	r2, [r11, r5, lsl #2]
	movs	r0, #1
	lsls	r0, r0, r5
	orr	r8, r8, r0
	mov	r0, r5
	bl	pool_pg
	bl	pool_lastend
	cbz	r0, 4f
	movs	r0, #1
	lsls	r0, r0, r5
	orr	r9, r9, r0
4:	adds	r5, r5, #1
	cmp	r5, #REC_NPG
	blo	3b
	bl	pool_clr
	movs	r5, #0			@ r5 = part
.Lsc_part:
	movs	r6, #0			@ r6 = 1: a complete copy found
	movs	r7, #0			@ r7 = its last page's word 2
	movs	r10, #0			@ r10 = page
.Lsc_cand:
	lsr	r0, r9, r10
	tst	r0, #1
	beq	.Lsc_cnext
	ldr	r12, [r11, r10, lsl #2]	@ r12 = a last page's word 2
	and	r0, r12, #15
	cmp	r0, r5
	bne	.Lsc_cnext
	cbz	r6, 1f
	lsrs	r0, r12, #8
	cmp	r0, r7, lsr #8
	bls	.Lsc_cnext		@ not newer than the one found
1:	ubfx	r3, r12, #4, #4		@ r3 = its index k: pages k - 1 .. 0 must be there
.Lsc_chk:
	cbz	r3, .Lsc_ok
	subs	r3, r3, #1
	bic	r0, r12, #0xF0
	orr	r0, r0, r3, lsl #4
	bl	pool_findx
	cmp	r0, #REC_NPG
	bhs	.Lsc_cnext		@ a page missing
	b	.Lsc_chk
.Lsc_ok:
	movs	r6, #1
	mov	r7, r12
.Lsc_cnext:
	adds	r10, r10, #1
	cmp	r10, #REC_NPG
	blo	.Lsc_cand
	cbz	r6, .Lsc_pnext
	ubfx	r3, r7, #4, #4		@ the winner's pages k .. 0
.Lsc_mark:
	bic	r0, r7, #0xF0
	orr	r0, r0, r3, lsl #4
	bl	pool_findx
	cmp	r0, #REC_NPG
	bhs	2f
	add	r1, r4, #RC_OWN
	orr	r2, r5, r3, lsl #4
	strb	r2, [r1, r0]
2:	subs	r3, r3, #1
	bpl	.Lsc_mark
	ldr	r0, [r4, #RC_FIN]
	movs	r1, #1
	lsls	r1, r1, r5
	orrs	r0, r0, r1
	str	r0, [r4, #RC_FIN]
.Lsc_pnext:
	adds	r5, r5, #1
	cmp	r5, #REC_NPART
	blo	.Lsc_part
	ldr	r0, [r4, #RC_SEQ]
	add	sp, sp, #4 * REC_NPG
	pop	{r4, r5, r6, r7, r8, r9, r10, r11, pc}

@ ----------------------------------------------------------------------------
@ pool_clr - r4 = OWN_REC: no page owned (RC_OWN, REC_NPG bytes), no finished part. Changes r0..r2.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	pool_clr, %function
pool_clr:
	mvn	r0, #0
	add	r1, r4, #RC_OWN
	movs	r2, #REC_NPG
1:	subs	r2, r2, #1
	strb	r0, [r1, r2]
	bne	1b
	str	r2, [r4, #RC_FIN]	@ 0
	bx	lr

@ ----------------------------------------------------------------------------
@ pool_ownfind - r1 = RC_OWN, r2 = byte wanted -> r0 = the page holding it, or REC_NPG. Changes r3.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	pool_ownfind, %function
pool_ownfind:
	movs	r0, #0
1:	ldrb	r3, [r1, r0]
	cmp	r3, r2
	beq	2f
	adds	r0, r0, #1
	cmp	r0, #REC_NPG
	blo	1b
2:	bx	lr

@ ----------------------------------------------------------------------------
@ pool_first - after pool_scan: r0 = the cursor of the first record of the winning copies, 0 none.
@ pool_seek - r0 = a winning copy's page, r1 = slot index: r0 = the cursor of the first record at
@   or after it (the copy's next pages, then the next parts' copies), 0 none.
@ Both change r0..r3, r12.
@ ----------------------------------------------------------------------------
	.global	pool_first
	.thumb_func
	.type	pool_first, %function
pool_first:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_REC
	add	r1, r4, #RC_OWN
	mvn	r2, #0			@ part -1: the search starts at part 0
	b	.Lsk_part

	.thumb_func
	.type	pool_seek, %function
pool_seek:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_REC
	mov	r5, r0			@ r5 = page
	mov	r6, r1			@ r6 = slot index
.Lsk_try:
	cmp	r6, #REC_SLOTS
	bhs	.Lsk_nextpg
	mov	r0, r5
	bl	pool_pg
	movs	r1, #12
	mla	r0, r6, r1, r0		@ the slot
	ldr	r1, [r0]
	adds	r1, r1, #1
	bne	.Lsk_out		@ a record
.Lsk_nextpg:
	add	r1, r4, #RC_OWN
	ldrb	r2, [r1, r5]
	adds	r2, r2, #0x10		@ the copy's next page
	bl	pool_ownfind
	cmp	r0, #REC_NPG
	blo	.Lsk_at
	ldrb	r2, [r1, r5]
	and	r2, r2, #15		@ then the next parts
.Lsk_part:
	adds	r2, r2, #1
	cmp	r2, #REC_NPART
	bhs	.Lsk_end
	bl	pool_ownfind		@ page index 0 of that part
	cmp	r0, #REC_NPG
	bhs	.Lsk_part
.Lsk_at:
	mov	r5, r0
	movs	r6, #1
	b	.Lsk_try
.Lsk_end:
	movs	r0, #0
.Lsk_out:
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ pool_read - r0 = cursor -> r0 = RC_BUF holding the record in the 16-byte form, r1 = the next
@   cursor (0: the end). Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.global	pool_read
	.thumb_func
	.type	pool_read, %function
pool_read:
	push	{r4, r5, r6, r7, r8, r9, lr}
	mov	r5, r0			@ r5 = slot
	bl	pool_apg
	mov	r6, r0			@ r6 = page
	bl	pool_pg
	sub	r7, r5, r0
	movs	r1, #12
	udiv	r7, r7, r1		@ r7 = slot index
	ldr	r4, =OWN_REC
	add	r1, r4, #RC_OWN
	ldrb	r1, [r1, r6]
	and	r1, r1, #15		@ r1 = part
	add	r4, r4, #RC_BUF
	ldm	r5, {r0, r2, r3}	@ X0, X1, X2
	ubfx	r12, r0, #16, #2
	cmp	r12, #3
	beq	.Lrd_spec
	uxtb	r8, r0			@ w0: cell, part, fi, ladder | phase << 4
	orr	r8, r8, r1, lsl #8
	ubfx	r9, r0, #8, #4
	orr	r8, r8, r9, lsl #16
	ubfx	r9, r0, #12, #6
	orr	r8, r8, r9, lsl #24
	str	r8, [r4, #0]
	ubfx	r8, r0, #18, #12	@ w1: A_V2 << 3 | A_I2 << 19
	lsls	r8, r8, #3
	ubfx	r9, r2, #0, #12
	orr	r8, r8, r9, lsl #19
	str	r8, [r4, #4]
	bic	r8, r3, #0xF0000000	@ w2: re
	add	r8, r8, #(120 << 23)
	str	r8, [r4, #8]
	lsrs	r9, r3, #28		@ r9 = m: bits 0..3
	lsrs	r12, r2, #12
	orr	r9, r9, r12, lsl #4	@ bits 4..23
	lsrs	r12, r0, #30
	orr	r9, r9, r12, lsl #24	@ bits 24..25
	ubfx	r12, r9, #20, #5	@ d
	cmp	r12, #0
	beq	1f			@ im = 0
	add	r12, r12, r8, lsr #23
	subs	r12, r12, #26		@ the exponent of im
	ubfx	r0, r9, #0, #20
	lsls	r0, r0, #3
	orr	r0, r0, r12, lsl #23
	lsrs	r12, r9, #25
	orr	r0, r0, r12, lsl #31
	b	2f
1:	movs	r0, #0
2:	str	r0, [r4, #12]		@ w3: im
	adds	r7, r7, #1
	b	.Lrd_next
.Lrd_spec:
	uxtb	r8, r0			@ w0: byte 0, part, byte 2, tag
	orr	r8, r8, r1, lsl #8
	ubfx	r9, r0, #8, #8
	orr	r8, r8, r9, lsl #16
	ubfx	r9, r0, #18, #8
	orr	r8, r8, r9, lsl #24
	str	r8, [r4, #0]
	str	r2, [r4, #4]
	str	r3, [r4, #8]
	ldr	r0, [r5, #12]		@ slot B word 0 = w3
	str	r0, [r4, #12]
	adds	r7, r7, #2
.Lrd_next:
	mov	r0, r6
	mov	r1, r7
	bl	pool_seek
	mov	r1, r0
	mov	r0, r4
	pop	{r4, r5, r6, r7, r8, r9, pc}

	.ltorg

@ ----------------------------------------------------------------------------
@ pool_free - r0 = a page the copy being written may take, or REC_NPG: first one of no winning
@   copy (not the copy's own); else one of the part's own winning
@   copy (the redo: that copy is given up, its RC_OWN entries and RC_FIN bit cleared).
@   Changes r0..r3, r12.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	pool_free, %function
pool_free:
	push	{r4, r5}
	ldr	r4, =OWN_REC
	ldr	r12, [r4, #RC_BUSY]	@ r12 = bit page: not to take
	add	r1, r4, #RC_OWN
	movs	r0, #0
2:	lsr	r2, r12, r0
	tst	r2, #1
	bne	3f
	ldrb	r2, [r1, r0]
	cmp	r2, #0xFF
	beq	.Lfr_out		@ free
3:	adds	r0, r0, #1
	cmp	r0, #REC_NPG
	blo	2b
	ldr	r5, [r4, #RC_PART]
	movs	r0, #0
4:	lsr	r2, r12, r0
	tst	r2, #1
	bne	5f
	ldrb	r2, [r1, r0]
	cmp	r2, #0xFF
	beq	5f
	and	r2, r2, #15
	cmp	r2, r5
	beq	6f			@ a page of the part's old copy
5:	adds	r0, r0, #1
	cmp	r0, #REC_NPG
	blo	4b
	b	.Lfr_out		@ none: REC_NPG
6:	movs	r3, #0			@ the old copy given up
7:	ldrb	r2, [r1, r3]
	cmp	r2, #0xFF
	beq	8f
	and	r2, r2, #15
	cmp	r2, r5
	bne	8f
	movs	r2, #0xFF
	strb	r2, [r1, r3]
8:	adds	r3, r3, #1
	cmp	r3, #REC_NPG
	blo	7b
	ldr	r2, [r4, #RC_FIN]
	movs	r3, #1
	lsls	r3, r3, r5
	bic	r2, r2, r3
	str	r2, [r4, #RC_FIN]
.Lfr_out:
	pop	{r4, r5}
	bx	lr

@ ----------------------------------------------------------------------------
@ pool_newpage - the next page of the copy being written (index RC_WIDX + 1; 0 while RC_WP is 0):
@   taken (pool_free), erased, its header programmed (the magic last); RC_WP its slot 1. Returns
@   r0 = FL_OK, FL_GATE (no page left) or the flash result. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.thumb_func
	.type	pool_newpage, %function
pool_newpage:
	push	{r4, r5, r6, r7, r8, lr}
	ldr	r4, =OWN_REC
	movs	r5, #0			@ r5 = page index
	ldr	r0, [r4, #RC_WP]
	cbz	r0, 1f
	ldr	r5, [r4, #RC_WIDX]
	adds	r5, r5, #1
1:	cmp	r5, #REC_NIDX
	bhs	.Lnp_full
	bl	pool_free
	cmp	r0, #REC_NPG
	bhs	.Lnp_full
	mov	r6, r0			@ r6 = page
	ldr	r0, [r4, #RC_BUSY]
	movs	r1, #1
	lsls	r1, r1, r6
	orrs	r0, r0, r1
	str	r0, [r4, #RC_BUSY]	@ the copy's own from now on
	ldr	r0, [r4, #RC_PART]
	orr	r0, r0, r5, lsl #4
	ldr	r1, [r4, #RC_CGEN]
	orr	r8, r0, r1, lsl #8	@ r8 = header word 2
	ldr	r0, =AMP_BASE
	bl	flash_amp_gate
	mov	r0, r6
	bl	pool_pg
	mov	r7, r0			@ r7 = page base
	bl	flash_erase_page
	cmp	r0, #FL_OK
	bne	.Lnp_close
	add	r0, r7, #REC_HCHK
	ldr	r1, [r4, #RC_SEQ]
	mvns	r1, r1
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lnp_close
	add	r0, r7, #REC_HCHK + 4
	mvn	r1, r8
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lnp_close
	adds	r0, r7, #4
	ldr	r1, [r4, #RC_SEQ]
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lnp_close
	adds	r0, r7, #8
	mov	r1, r8
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lnp_close
	mov	r0, r7
	ldr	r1, =REC_MAGIC
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lnp_close
	adds	r0, r7, #12
	str	r0, [r4, #RC_WP]
	str	r6, [r4, #RC_WPG]
	str	r5, [r4, #RC_WIDX]
	movs	r0, #FL_OK
.Lnp_close:
	mov	r5, r0
	movs	r0, #0
	bl	flash_amp_gate		@ closed
	mov	r0, r5
	pop	{r4, r5, r6, r7, r8, pc}
.Lnp_full:
	movs	r0, #FL_GATE
	pop	{r4, r5, r6, r7, r8, pc}

@ ----------------------------------------------------------------------------
@ pool_begin - r0 = part (0..14), r1 = 1: a new run (sequence + 1). A new copy (copy number above
@   any in the pool) with its first page. The caller has checked that a run exists when r1 = 0.
@   Returns r0 = FL_OK, FL_GATE (bad part, not REC_PLAN pages to take) or the flash result; on a failure the caller
@   calls pool_end. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.global	pool_begin
	.thumb_func
	.type	pool_begin, %function
pool_begin:
	push	{r4, r5, r6, lr}
	ldr	r4, =OWN_REC
	mov	r5, r0
	mov	r6, r1
	cmp	r5, #REC_NPART
	bhs	.Lbg_bad
	movs	r0, #0
	str	r0, [r4, #RC_WP]
	str	r0, [r4, #RC_BUSY]
	str	r5, [r4, #RC_PART]
	bl	pool_scan
	ldr	r0, [r4, #RC_GEN]
	adds	r0, r0, #1
	bic	r0, r0, #0xFF000000	@ 24 bits
	str	r0, [r4, #RC_CGEN]
	cbz	r6, 2f
	ldr	r0, [r4, #RC_SEQ]	@ a new run: every page of the old one is free
	adds	r0, r0, #1
	str	r0, [r4, #RC_SEQ]
	bl	pool_clr
2:	add	r1, r4, #RC_OWN		@ room for a whole resistor (REC_PLAN pages), else not begun:
	movs	r0, #0			@   r0 = pages free or of the part's old copy (pool_free)
	movs	r2, #0
3:	ldrb	r3, [r1, r2]
	cmp	r3, #0xFF
	beq	4f
	and	r3, r3, #15
	cmp	r3, r5
	bne	5f
4:	adds	r0, r0, #1
5:	adds	r2, r2, #1
	cmp	r2, #REC_NPG
	blo	3b
	cmp	r0, #REC_PLAN
	blo	.Lbg_bad
	bl	pool_newpage
	pop	{r4, r5, r6, pc}
.Lbg_bad:
	movs	r0, #FL_GATE
	pop	{r4, r5, r6, pc}

@ ----------------------------------------------------------------------------
@ pool_end - the copy being written is closed (complete or not) and the table read again
@   (pool_scan). Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.global	pool_end
	.thumb_func
	.type	pool_end, %function
pool_end:
	ldr	r1, =OWN_REC
	movs	r0, #0
	str	r0, [r1, #RC_WP]
	str	r0, [r1, #RC_BUSY]
	b	pool_scan

@ ----------------------------------------------------------------------------
@ pool_room - r0 = 1 when the copy being written can still take a point, its factory record and
@   its end record (5 slots in its page, or another page to take), else 0. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.global	pool_room
	.thumb_func
	.type	pool_room, %function
pool_room:
	push	{r4, lr}
	ldr	r4, =OWN_REC
	ldr	r0, [r4, #RC_WP]
	cbz	r0, 2f
	ldr	r0, [r4, #RC_WPG]
	bl	pool_pg
	add	r0, r0, #REC_HCHK
	ldr	r1, [r4, #RC_WP]
	subs	r0, r0, r1
	cmp	r0, #5 * 12
	bhs	1f
	ldr	r0, [r4, #RC_WIDX]
	adds	r0, r0, #1
	cmp	r0, #REC_NIDX
	bhs	2f
	bl	pool_free
	cmp	r0, #REC_NPG
	bhs	2f
1:	movs	r0, #1
	pop	{r4, pc}
2:	movs	r0, #0
	pop	{r4, pc}

@ ----------------------------------------------------------------------------
@ pool_put - r0..r3 = a record in the 16-byte form (w0..w3; a point has w1 = A_V2 << 3 | A_I2 <<
@   19): encoded and programmed into the copy being written (a new page when it does not fit).
@   Returns r0 = FL_OK with r1 = 1 written / 0 a point not storable (re or im outside the
@   format: left out), FL_GATE (no copy open, no page left) or the flash result. Keeps r4..r11.
@ ----------------------------------------------------------------------------
	.global	pool_put
	.thumb_func
	.type	pool_put, %function
pool_put:
	push	{r4, r5, r6, r7, r8, r9, r10, lr}
	ldr	r4, =OWN_REC
	lsrs	r12, r0, #24
	cmp	r12, #0xF0
	bhs	.Lpt_spec
	sub	r8, r2, #(120 << 23)	@ r8 = re28
	cmp	r8, #0x10000000
	bhs	.Lpt_skip		@ re <= 0, too small, too large or not finite
	lsls	r12, r3, #1
	beq	.Lpt_m0			@ im = +-0
	ubfx	r9, r3, #23, #8
	cmp	r9, #0xFF
	beq	.Lpt_skip		@ im not finite
	ubfx	r12, r2, #23, #8
	subs	r9, r9, r12
	adds	r9, r9, #26		@ r9 = d
	cmp	r9, #1
	blt	.Lpt_m0			@ below re x 2^-25: 0
	ubfx	r12, r3, #0, #23
	adds	r12, r12, #4
	lsrs	r12, r12, #3		@ the mantissa rounded to 20 bits
	cmp	r12, #0x100000
	itt	hs
	movhs	r12, #0
	addhs	r9, r9, #1
	cmp	r9, #31
	bgt	.Lpt_skip		@ |im| >= 32 re
	orr	r12, r12, r9, lsl #20
	lsrs	r9, r3, #31
	orr	r9, r12, r9, lsl #25	@ r9 = m
	b	1f
.Lpt_m0:
	movs	r9, #0
1:	uxtb	r5, r0			@ X0
	ubfx	r12, r0, #16, #4
	orr	r5, r5, r12, lsl #8
	ubfx	r12, r0, #24, #6
	orr	r5, r5, r12, lsl #12
	ubfx	r12, r1, #3, #12
	orr	r5, r5, r12, lsl #18
	lsrs	r12, r9, #24
	orr	r5, r5, r12, lsl #30
	ubfx	r6, r1, #19, #12	@ X1
	ubfx	r12, r9, #4, #20
	orr	r6, r6, r12, lsl #12
	orr	r7, r8, r9, lsl #28	@ X2
	movs	r8, #1			@ r8 = slots
	b	.Lpt_room
.Lpt_spec:
	uxtb	r5, r0			@ slot A
	ubfx	r12, r0, #16, #8
	orr	r5, r5, r12, lsl #8
	orr	r5, r5, #3 << 16
	lsrs	r12, r0, #24
	orr	r5, r5, r12, lsl #18
	mov	r6, r1
	mov	r7, r2
	mov	r9, r3			@ slot B word 0
	movs	r8, #2
.Lpt_room:
	ldr	r0, [r4, #RC_WP]
	cmp	r0, #0
	beq	.Lpt_gate
	ldr	r0, [r4, #RC_WPG]
	bl	pool_pg
	add	r0, r0, #REC_HCHK	@ the page's end of slots
	ldr	r1, [r4, #RC_WP]
	movs	r2, #12
	mla	r1, r8, r2, r1
	cmp	r1, r0
	bls	.Lpt_go
	bl	pool_newpage
	cmp	r0, #FL_OK
	bne	.Lpt_out
.Lpt_go:
	ldr	r0, =AMP_BASE
	bl	flash_amp_gate
	ldr	r10, [r4, #RC_WP]
	mov	r0, r10
	mov	r1, r5
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lpt_close
	adds	r0, r10, #4
	mov	r1, r6
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lpt_close
	adds	r0, r10, #8
	mov	r1, r7
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lpt_close
	cmp	r8, #2
	bne	.Lpt_adv
	adds	r0, r10, #12
	mov	r1, r9
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lpt_close
	adds	r0, r10, #16
	movs	r1, #0
	bl	flash_word
	cmp	r0, #FL_OK
	bne	.Lpt_close
	adds	r0, r10, #20
	movs	r1, #0
	bl	flash_word		@ last: the record is complete
	cmp	r0, #FL_OK
	bne	.Lpt_close
.Lpt_adv:
	movs	r1, #12
	mla	r10, r8, r1, r10
	str	r10, [r4, #RC_WP]
	movs	r0, #FL_OK
.Lpt_close:
	mov	r10, r0
	movs	r0, #0
	bl	flash_amp_gate		@ closed
	mov	r0, r10
	movs	r1, #1
.Lpt_out:
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}
.Lpt_skip:
	movs	r0, #FL_OK
	movs	r1, #0
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}
.Lpt_gate:
	movs	r0, #FL_GATE
	pop	{r4, r5, r6, r7, r8, r9, r10, pc}

	.ltorg
