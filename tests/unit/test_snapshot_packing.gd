extends GutTest
## A snapshot's motion packed into bytes (ShipSnapshots.encode_state): the
## position stays a double, the rest single precision. As plain Variants the
## same arguments were about 150 bytes; packed, 84.

const OLD_VARIANT_BYTES_MIN_SAVING := 50


func test_position_survives_exactly() -> void:
	# Far from the origin (Babylon 5 at 1 AU-scale coordinates): a single
	# precision position would be metres off.
	var at := Vector3(149_597_870_700.25, -7_654_321.125, 12_345.5)
	var t := Transform3D(Basis.IDENTITY, at)
	var s := ShipSnapshots.decode_state(ShipSnapshots.encode_state(t, Vector3.ZERO, Vector3.ZERO))
	assert_not_null(s)
	assert_eq(s.transform.origin, at)


func test_orientation_survives_within_single_precision() -> void:
	var basis := Basis(Vector3(0.3, -0.5, 0.8).normalized(), 2.1)
	var t := Transform3D(basis, Vector3.ZERO)
	var s := ShipSnapshots.decode_state(ShipSnapshots.encode_state(t, Vector3.ZERO, Vector3.ZERO))
	for axis in 3:
		assert_true(s.transform.basis[axis].is_equal_approx(basis[axis]) or \
				s.transform.basis[axis].distance_to(basis[axis]) < 1e-6, "axis %d" % axis)


func test_velocities_survive_within_single_precision() -> void:
	# A fast ship at 20 km/s (the speed cap) and a spin at 1350 deg/s (its cap).
	var v := Vector3(19_000.123, -4_000.5, 250.75)
	var w := Vector3(0.0, 23.56, -1.1)
	var s := ShipSnapshots.decode_state(ShipSnapshots.encode_state(Transform3D.IDENTITY, v, w))
	assert_lt(s.linear_velocity.distance_to(v), 0.01, "under a centimetre a second")
	assert_lt(s.angular_velocity.distance_to(w), 1e-5)


func test_packet_is_84_bytes_and_much_smaller_than_variants() -> void:
	var t := Transform3D(Basis.IDENTITY, Vector3(1.0, 2.0, 3.0))
	var v := Vector3(100.0, 0.0, 0.0)
	var w := Vector3(0.0, 1.0, 0.0)
	var packed := ShipSnapshots.encode_state(t, v, w)
	assert_eq(packed.size(), ShipSnapshots.STATE_BYTES)
	assert_eq(ShipSnapshots.STATE_BYTES, 84)
	var as_variants := var_to_bytes([t, v, w]).size()
	assert_gt(as_variants - packed.size(), OLD_VARIANT_BYTES_MIN_SAVING,
			"packing saves at least %d bytes over Variants" % OLD_VARIANT_BYTES_MIN_SAVING)


func test_a_packet_of_the_wrong_size_is_refused() -> void:
	# From the server, but check anyway: a truncated or padded packet must not
	# half-decode into a ship's state.
	var good := ShipSnapshots.encode_state(Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO)
	var short := good.slice(0, good.size() - 1)
	assert_null(ShipSnapshots.decode_state(short))
	assert_null(ShipSnapshots.decode_state(null))
	assert_null(ShipSnapshots.decode_state(good + PackedByteArray([0])))
