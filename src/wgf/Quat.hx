package wgf;

/**
    A rotation, as a unit quaternion: 4 floats, x, y, z, and w. The identity is (0, 0, 0, 1).

    It is wgf_quat.h's math in Haxe, on every target: each call has its C call's name, its parameters
    in the same order, and its result within a float's precision. `wgf_quat_mul(a, b)` is
    `a.mul(b)`. Rotations are right-handed.

    Its trigonometry is Trig's, not the platform's, so its results have the same bits on every
    target. They aren't C's own bits: C rounds each step to 32 bits, and a Float has 64.

    An actor's rotation is three angles (`actor.getRotation()`), which fromEuler accepts and
    toEuler returns. So a joint is turned over its clip's pose by:

        Quat.fromEuler(joint.getRotation(angles), pose); // angles, a Vec3, and pose, a Quat, are kept
        turn.mul(pose, pose).toEuler(angles);
        joint.setRotation(angles.x, angles.y, angles.z);

    A call that returns a Quat or a Vec3 accepts one to fill, as those do, so code run each frame
    doesn't make any; without one, it makes one. The one filled may be one of the call's own.
**/
class Quat {
	// a cosine and a sine, filled by Trig.cosSin
	static final part = new Vec2();

	public var x:Float;
	public var y:Float;
	public var z:Float;
	public var w:Float;

	/** Creates a rotation of four floats, the identity by default. **/
	public inline function new(x:Float = 0, y:Float = 0, z:Float = 0, w:Float = 1) {
		this.x = x;
		this.y = y;
		this.z = z;
		this.w = w;
	}

	public function set(x:Float, y:Float, z:Float, w:Float):Quat {
		this.x = x;
		this.y = y;
		this.z = z;
		this.w = w;
		return this;
	}

	/** Returns the identity, (0, 0, 0, 1). **/
	public static function identity(?into:Quat):Quat
		return fill(into, 0, 0, 0, 1);

	/**
	    Returns a turn of `radians` about `axis`, right-handed.

	    `axis` needn't be unit length. A zero axis yields the identity.
	**/
	public static function fromAxisAngle(axis:Vec3, radians:Float, ?into:Quat):Quat
		return turn(axis.x, axis.y, axis.z, radians, into);

	/**
	    Returns a rotation from three angles in radians: about x, then y, then z.

	    Each turn is about the fixed axes: roll, then pitch, then yaw. As a product, that is z
	    times y times x.
	**/
	public static function fromEuler(radians:Vec3, ?into:Quat):Quat {
		final rx = radians.x, ry = radians.y, rz = radians.z;
		Trig.cosSin(rx * 0.5, part);
		final cx = part.x, sx = part.y;
		Trig.cosSin(ry * 0.5, part);
		final cy = part.x, sy = part.y;
		Trig.cosSin(rz * 0.5, part);
		final cz = part.x, sz = part.y;
		return fill(into, sx * cy * cz - cx * sy * sz, cx * sy * cz + sx * cy * sz, cx * cy * sz - sx * sy * cz,
			cx * cy * cz + sx * sy * sz);
	}

	/**
	    Returns the rotation that turns the -z axis to `forward`, and +y as near to `up` as it can.

	    This is how a camera or a light, which looks down its -z, is aimed. `forward` and `up`
	    don't need unit length. Returns the identity if `forward` is zero, or along `up`.
	**/
	public static function lookRotation(forward:Vec3, up:Vec3, ?into:Quat):Quat {
		// the rotation matrix's columns: x (up cross z), y (z cross x), and z (away from forward)
		final fl = length(forward.x, forward.y, forward.z);
		if (fl == 0)
			return identity(into);
		final zx = -forward.x / fl, zy = -forward.y / fl, zz = -forward.z / fl;
		var xx = up.y * zz - up.z * zy, xy = up.z * zx - up.x * zz, xz = up.x * zy - up.y * zx;
		final xl = length(xx, xy, xz);
		if (xl == 0)
			return identity(into);
		xx /= xl;
		xy /= xl;
		xz /= xl;
		final yx = zy * xz - zz * xy, yy = zz * xx - zx * xz, yz = zx * xy - zy * xx;
		final trace = xx + yy + zz;
		if (trace > 0) {
			final s = Math.sqrt(trace + 1) * 2;
			return unit((yz - zy) / s, (zx - xz) / s, (xy - yx) / s, 0.25 * s, into);
		}
		if (xx > yy && xx > zz) {
			final s = Math.sqrt(1 + xx - yy - zz) * 2;
			return unit(0.25 * s, (yx + xy) / s, (zx + xz) / s, (yz - zy) / s, into);
		}
		if (yy > zz) {
			final s = Math.sqrt(1 + yy - xx - zz) * 2;
			return unit((yx + xy) / s, 0.25 * s, (zy + yz) / s, (zx - xz) / s, into);
		}
		final s = Math.sqrt(1 + zz - xx - yy) * 2;
		return unit((zx + xz) / s, (zy + yz) / s, 0.25 * s, (xy - yx) / s, into);
	}

	/**
	    Returns the shortest turn that takes direction `from` to direction `to`.

	    Either may be any length. Returns the identity if either has no length.
	**/
	public static function fromTo(from:Vec3, to:Vec3, ?into:Quat):Quat {
		final lf = length(from.x, from.y, from.z), lt = length(to.x, to.y, to.z);
		if (lf == 0 || lt == 0)
			return identity(into);
		final ax = from.x / lf, ay = from.y / lf, az = from.z / lf;
		final bx = to.x / lt, by = to.y / lt, bz = to.z / lt;
		final d = ax * bx + ay * by + az * bz;
		if (d < -0.999999) {
			// opposite: half a turn about any axis across them, x cross a, or y cross a where a is along x
			return length(0, -az, ay) < 1e-6 ? turn(az, 0, -ax, Math.PI, into) : turn(0, -az, ay, Math.PI, into);
		}
		return unit(ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx, 1 + d, into);
	}

	/**
	    Returns the three angles, in radians, that fromEuler accepts for this unit quaternion.

	    - x and z are in -pi..pi.
	    - y is in -pi/2..pi/2.

	    Where y is +-pi/2 (gimbal lock), x and z share one turn, and x is returned as 0.
	**/
	public function toEuler(?into:Vec3):Vec3 {
		final sinY = 2 * (w * y - z * x);
		if (sinY >= 0.99999 || sinY <= -0.99999)
			return (into != null ? into : new Vec3()).set(0, sinY > 0 ? Math.PI / 2 : -Math.PI / 2, 
				-2 * Trig.atan2(x, w) * (sinY > 0 ? -1 : 1));
		return (into != null ? into : new Vec3()).set(Trig.atan2(2 * (w * x + y * z), 1 - 2 * (x * x + y * y)), Trig.asin(sinY),
			Trig.atan2(2 * (w * z + x * y), 1 - 2 * (y * y + z * z)));
	}

	/** Returns `b`, then this: rotating by the result is rotating by `b` and then by this. **/
	public function mul(b:Quat, ?into:Quat):Quat
		return fill(into, w * b.x + x * b.w + y * b.z - z * b.y, w * b.y - x * b.z + y * b.w + z * b.x,
			w * b.z + x * b.y - y * b.x + z * b.w, w * b.w - x * b.x - y * b.y - z * b.z);

	public function dot(b:Quat):Float
		return x * b.x + y * b.y + z * b.z + w * b.w;

	/** Returns the inverse of this unit quaternion. **/
	public function conjugate(?into:Quat):Quat
		return fill(into, -x, -y, -z, w);

	/** Returns this at length 1. A zero quaternion yields the identity. **/
	public function normalize(?into:Quat):Quat
		return unit(x, y, z, w, into);

	/** Returns `v` rotated by this unit quaternion. **/
	public function rotate(v:Vec3, ?into:Vec3):Vec3 {
		final tx = 2 * (y * v.z - z * v.y), ty = 2 * (z * v.x - x * v.z), tz = 2 * (x * v.y - y * v.x);
		final rx = v.x + tx * w + (y * tz - z * ty);
		final ry = v.y + ty * w + (z * tx - x * tz);
		final rz = v.z + tz * w + (x * ty - y * tx);
		return (into != null ? into : new Vec3()).set(rx, ry, rz);
	}

	/**
	    Returns the rotation from this (at `t` = 0) to `b` (at `t` = 1).

	    It turns along the shorter arc, at a steady angular speed.
	**/
	public function slerp(b:Quat, t:Float, ?into:Quat):Quat {
		final signed = dot(b);
		final d = Math.abs(signed);
		var wa = 1 - t, wb = t;
		if (d <= 0.9995) { // past it they're nearly the same: a straight blend is as good, and stable
			// sin(u angle) / s is the farther end's weight, u the part turned from the nearer, whose own, sin((1 - u) angle) / s,
			// is cos(u angle) - d sin(u angle) / s: one cosine and sine do
			final nearThis = t <= 0.5;
			Trig.cosSin((nearThis ? t : 1 - t) * Trig.acos(d), part);
			final far = part.y / Math.sqrt((1 - d) * (1 + d)), near = part.x - d * far;
			wa = nearThis ? near : far;
			wb = nearThis ? far : near;
		}
		if (signed < 0) // the shorter way round
			wb = -wb;
		return unit(wa * x + wb * b.x, wa * y + wb * b.y, wa * z + wb * b.z, wa * w + wb * b.w, into);
	}

	/**
	    Returns the rotation from this to `b` at `t`, blended straight and then normalized.

	    It is a cheaper slerp, for small steps.
	**/
	public function nlerp(b:Quat, t:Float, ?into:Quat):Quat {
		final s = dot(b) < 0 ? -1 : 1;
		return unit(x + (b.x * s - x) * t, y + (b.y * s - y) * t, z + (b.z * s - z) * t, w + (b.w * s - w) * t, into);
	}

	public function toString():String
		return '($x, $y, $z, $w)';

	static function fill(into:Null<Quat>, x:Float, y:Float, z:Float, w:Float):Quat
		return (into != null ? into : new Quat()).set(x, y, z, w);

	static function unit(x:Float, y:Float, z:Float, w:Float, into:Null<Quat>):Quat {
		final l = Math.sqrt(x * x + y * y + z * z + w * w);
		return l <= 0 ? identity(into) : fill(into, x / l, y / l, z / l, w / l);
	}

	static function turn(x:Float, y:Float, z:Float, radians:Float, into:Null<Quat>):Quat {
		final l = length(x, y, z);
		if (l == 0)
			return identity(into);
		Trig.cosSin(radians * 0.5, part);
		final s = part.y / l;
		return fill(into, x * s, y * s, z * s, part.x);
	}

	static function length(x:Float, y:Float, z:Float):Float
		return Math.sqrt(x * x + y * y + z * z);
}
