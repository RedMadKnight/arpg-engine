#include "d3_cloth.h"
#include "d3_game.h"
#include "d3_particles.h"
#include "d3_ragdoll.h"
#include "d3_walk_grid.h"

#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

static void initialize_d3native(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(D3Cloth);
	GDREGISTER_CLASS(D3Game);
	GDREGISTER_CLASS(D3Particles);
	GDREGISTER_CLASS(D3Ragdoll);
	GDREGISTER_CLASS(D3WalkGrid);
}

static void uninitialize_d3native(ModuleInitializationLevel level) {
	(void)level;
}

extern "C" {
GDExtensionBool GDE_EXPORT d3native_init(GDExtensionInterfaceGetProcAddress get_proc_address,
		const GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
	init.register_initializer(initialize_d3native);
	init.register_terminator(uninitialize_d3native);
	init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
}
