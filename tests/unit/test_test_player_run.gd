extends GutTest
## A test player's scripted run (TestPlayerRun) exists only when a flag asks for
## one. The steps themselves need a server and a client: the join smoke test
## runs --launch and --trade; the scripts in tests/lag take the other flags.


func _run_for(flags: Array) -> TestPlayerRun:
	var args := PackedStringArray(["--testplayer", "--faction=Babylon 5"] + flags)
	return TestPlayerRun.for_options(LaunchOptions.parse(args), null)


func test_no_run_without_a_flag_that_starts_one() -> void:
	assert_null(_run_for([]))
	# These add steps to --launch or --gun; alone they do nothing.
	for flag in ["--fire", "--fly", "--fly-out", "--dock", "--jump", "--trade"]:
		assert_null(_run_for([flag]), flag)


func test_launch_and_gun_each_make_a_run() -> void:
	for flag in ["--launch", "--gun"]:
		var run: TestPlayerRun = autofree(_run_for([flag]))
		assert_not_null(run, flag)
