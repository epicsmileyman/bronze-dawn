extends Node
## First autoload of the test programs (added by build.sh, never in the game itself): lays patch.pck, if there is one
## beside the exe, over the built-in files before any other script is loaded. Made by build.sh with PATCH_ONLY=1.
func _init() -> void:
	var p := OS.get_executable_path().get_base_dir().path_join("patch.pck")
	if FileAccess.file_exists(p):
		print("PATCH ", "laid over: " if ProjectSettings.load_resource_pack(p) else "FAILED: ", FileAccess.get_md5(p))
