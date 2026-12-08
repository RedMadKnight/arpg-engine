// An appearance as a glTF 2.0 binary (GLB), laid out like d3sno's export (appearance.py, to_gltf):
// bone i is node i ("bone_<i>_<HASH>", parent-relative transform), one skin over every bone with the
// skinning inverse binds, an added "d3sno_skin_root" above the root bones when there are several,
// and one mesh node per sub-object with geometry (high-poly set, then the low-poly set as
// "lowpoly_..."). Stored axes are kept (+z up), as in the export.
//
// Not yet: materials and textures, cloth skinning of fat draws, the extras the export writes.
#pragma once

#include "appearance.h"

#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

std::vector<uint8_t> appearance_glb(const Appearance &app, bool low_poly = true);

// The node name of each sub-object (same order as app.sub_objects), as the export names them:
// the ps3 name with characters other than letters, digits, "_-." as "_", else "subobject_<i>";
// "lowpoly_" before the low-poly set; a name used more than once in the file gets "__sub<i>".
std::vector<std::string> sub_object_names(const Appearance &app);

}  // namespace d3
