extends RefCounted
## Tiny offline "does this sound like the pet's name?" matcher.
## MFCC features + dynamic time warping against the child's own recordings.

const SR := 16000.0
const FRAME := 400        # 25 ms
const HOP := 160          # 10 ms
const NFFT := 512
const NMEL := 24
const NCEP := 12

static var _mel: Array = []
static var _win := PackedFloat32Array()


static func _setup() -> void:
	if _mel.size() > 0:
		return
	_win.resize(FRAME)
	for i in FRAME:
		_win[i] = 0.5 - 0.5 * cos(TAU * i / (FRAME - 1))
	var mel_lo := 2595.0 * log(1.0 + 80.0 / 700.0) / log(10.0)
	var mel_hi := 2595.0 * log(1.0 + 5000.0 / 700.0) / log(10.0)
	var pts := []
	for i in NMEL + 2:
		var m := lerpf(mel_lo, mel_hi, float(i) / (NMEL + 1))
		var hz := 700.0 * (pow(10.0, m / 2595.0) - 1.0)
		pts.append(int(floor((NFFT + 1) * hz / SR)))
	for b in NMEL:
		var f := PackedFloat32Array(); f.resize(NFFT / 2 + 1)
		var l: int = pts[b]; var c: int = pts[b + 1]; var r: int = pts[b + 2]
		for k in range(l, c):
			f[k] = float(k - l) / max(1, c - l)
		for k in range(c, r + 1):
			if k < f.size():
				f[k] = float(r - k) / max(1, r - c)
		_mel.append(f)


## mono samples at `rate` -> trimmed 16 kHz mono
static func prepare(samples: PackedFloat32Array, rate: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var step := rate / SR
	var n := int(samples.size() / step)
	out.resize(n)
	for i in n:
		var p := i * step
		var a := int(p)
		var t := p - a
		var b := mini(a + 1, samples.size() - 1)
		out[i] = samples[a] * (1.0 - t) + samples[b] * t
	return _trim(out)


static func _trim(x: PackedFloat32Array) -> PackedFloat32Array:
	# cut leading/trailing quiet parts (energy below 12% of the loudest 20 ms block)
	var blk := 320
	var nb := x.size() / blk
	if nb < 3:
		return x
	var en := PackedFloat32Array(); en.resize(nb)
	var mx := 0.0
	for i in nb:
		var s := 0.0
		for k in blk:
			var v := x[i * blk + k]; s += v * v
		en[i] = sqrt(s / blk); mx = maxf(mx, en[i])
	var th := mx * 0.12
	var a := 0
	while a < nb and en[a] < th:
		a += 1
	var b := nb - 1
	while b > a and en[b] < th:
		b -= 1
	a = maxi(0, a - 2); b = mini(nb - 1, b + 2)
	return x.slice(a * blk, (b + 1) * blk)


static func features(x: PackedFloat32Array) -> Array:
	_setup()
	var frames: Array = []
	var re := PackedFloat32Array(); re.resize(NFFT)
	var im := PackedFloat32Array(); im.resize(NFFT)
	var i0 := 0
	# pre-emphasis copy
	var y := PackedFloat32Array(); y.resize(x.size())
	for i in x.size():
		y[i] = x[i] - (0.97 * x[i - 1] if i > 0 else 0.0)
	while i0 + FRAME <= y.size():
		for k in NFFT:
			re[k] = y[i0 + k] * _win[k] if k < FRAME else 0.0
			im[k] = 0.0
		_fft(re, im)
		var logm := PackedFloat32Array(); logm.resize(NMEL)
		for b in NMEL:
			var f: PackedFloat32Array = _mel[b]
			var s := 1e-8
			for k in NFFT / 2 + 1:
				if f[k] > 0.0:
					s += f[k] * (re[k] * re[k] + im[k] * im[k])
			logm[b] = log(s)
		var cep := PackedFloat32Array(); cep.resize(NCEP)
		for c in NCEP:
			var s := 0.0
			for b in NMEL:
				s += logm[b] * cos(PI * (c + 1) * (b + 0.5) / NMEL)
			cep[c] = s
		frames.append(cep)
		i0 += HOP
	# cepstral mean normalisation (removes mic / room colouring)
	if frames.size() > 0:
		var mean := PackedFloat32Array(); mean.resize(NCEP)
		for f in frames:
			for c in NCEP:
				mean[c] += f[c]
		for c in NCEP:
			mean[c] /= frames.size()
		for f in frames:
			for c in NCEP:
				f[c] -= mean[c]
	return frames


static func _fft(re: PackedFloat32Array, im: PackedFloat32Array) -> void:
	var n := re.size()
	var j := 0
	for i in range(1, n):
		var bit := n >> 1
		while j & bit:
			j ^= bit; bit >>= 1
		j ^= bit
		if i < j:
			var t := re[i]; re[i] = re[j]; re[j] = t
			t = im[i]; im[i] = im[j]; im[j] = t
	var len := 2
	while len <= n:
		var ang := -TAU / len
		var wr := cos(ang); var wi := sin(ang)
		var i := 0
		while i < n:
			var cr := 1.0; var ci := 0.0
			for k in len / 2:
				var a := i + k; var b := a + len / 2
				var tr := re[b] * cr - im[b] * ci
				var ti := re[b] * ci + im[b] * cr
				re[b] = re[a] - tr; im[b] = im[a] - ti
				re[a] += tr; im[a] += ti
				var ncr := cr * wr - ci * wi
				ci = cr * wi + ci * wr; cr = ncr
			i += len
		len <<= 1


## average per-step distance along the best warping path (lower = more alike)
static func dtw(a: Array, b: Array) -> float:
	var n := a.size(); var m := b.size()
	if n == 0 or m == 0:
		return 1e9
	# reject wildly different lengths early
	if float(maxi(n, m)) / mini(n, m) > 2.2:
		return 1e9
	var INF := 1e18
	var prev := PackedFloat64Array(); prev.resize(m + 1); prev.fill(INF); prev[0] = 0.0
	var plen := PackedInt32Array(); plen.resize(m + 1)
	var cur := PackedFloat64Array(); cur.resize(m + 1)
	var clen := PackedInt32Array(); clen.resize(m + 1)
	for i in range(1, n + 1):
		cur.fill(INF); cur[0] = INF
		var fa: PackedFloat32Array = a[i - 1]
		for j in range(1, m + 1):
			var fb: PackedFloat32Array = b[j - 1]
			var d := 0.0
			for c in NCEP:
				var t := fa[c] - fb[c]; d += t * t
			d = sqrt(d)
			var best := prev[j - 1]; var bl := plen[j - 1]
			if prev[j] < best:
				best = prev[j]; bl = plen[j]
			if cur[j - 1] < best:
				best = cur[j - 1]; bl = clen[j - 1]
			cur[j] = best + d; clen[j] = bl + 1
		var t1 := prev; prev = cur; cur = t1
		var t2 := plen; plen = clen; clen = t2
	return prev[m] / max(1, plen[m])
