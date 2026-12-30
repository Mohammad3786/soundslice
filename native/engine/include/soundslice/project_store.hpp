#ifndef SOUNDSLICE_PROJECT_STORE_HPP
#define SOUNDSLICE_PROJECT_STORE_HPP

#include "types.hpp"

#include <string>

namespace soundslice {

std::string serializeProjectJson(const Project& project);
bool deserializeProjectJson(const std::string& jsonText, Project& outProject, std::string& errOut);

std::string serializeTrackJson(const Track& track);
bool deserializeTrackJson(const std::string& jsonText, Track& outTrack, std::string& errOut);

std::string serializeTracksSnapshot(const Project& project);
bool restoreTracksSnapshot(Project& project, const std::string& jsonText, std::string& errOut);

bool saveProjectAtomic(const Project& project, const std::string& filePath, std::string& errOut);
bool loadProjectFile(const std::string& filePath, Project& outProject, std::string& errOut);

} // namespace soundslice

#endif // SOUNDSLICE_PROJECT_STORE_HPP
