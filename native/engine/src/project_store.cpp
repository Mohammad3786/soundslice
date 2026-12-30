#include "soundslice/project_store.hpp"
#include "soundslice/json_min.hpp"

#include <cstdio>
#include <fstream>
#include <sstream>

namespace soundslice {

namespace {

json::Value effectToJson(const Effect& fx) {
    json::Value obj = json::Value::makeObj();
    obj.objVal["type"] = json::Value::makeStr(effectTypeToString(fx.type));
    obj.objVal["enabled"] = json::Value::makeBool(fx.enabled);
    json::Value arr = json::Value::makeArr();
    for (float p : fx.params) arr.arrVal.push_back(json::Value::makeNum(p));
    obj.objVal["params"] = std::move(arr);
    return obj;
}

Effect effectFromJson(const json::Value& v) {
    Effect fx = Effect::makeDefault(effectTypeFromString(v.getStr("type", "gain")));
    fx.enabled = v.getBool("enabled", false);
    if (const json::Value* params = v.get("params"); params && params->isArr()) {
        fx.params.clear();
        for (const auto& p : params->arrVal) {
            fx.params.push_back(static_cast<float>(p.numVal));
        }
    }
    return fx;
}

json::Value clipToJson(const Clip& c) {
    json::Value obj = json::Value::makeObj();
    obj.objVal["id"] = json::Value::makeStr(c.id);
    obj.objVal["sourceId"] = json::Value::makeStr(c.sourceId);
    obj.objVal["timelineStartMs"] = json::Value::makeNum(static_cast<double>(c.timelineStartMs));
    obj.objVal["sourceInMs"] = json::Value::makeNum(static_cast<double>(c.sourceInMs));
    obj.objVal["sourceOutMs"] = json::Value::makeNum(static_cast<double>(c.sourceOutMs));
    obj.objVal["fadeInMs"] = json::Value::makeNum(static_cast<double>(c.fadeInMs));
    obj.objVal["fadeOutMs"] = json::Value::makeNum(static_cast<double>(c.fadeOutMs));
    obj.objVal["fadeInCurve"] = json::Value::makeNum(static_cast<double>(c.fadeInCurve));
    obj.objVal["fadeOutCurve"] = json::Value::makeNum(static_cast<double>(c.fadeOutCurve));
    return obj;
}

Clip clipFromJson(const json::Value& v) {
    Clip c;
    c.id = v.getStr("id");
    c.sourceId = v.getStr("sourceId");
    c.timelineStartMs = v.getInt("timelineStartMs", 0);
    c.sourceInMs = v.getInt("sourceInMs", 0);
    c.sourceOutMs = v.getInt("sourceOutMs", 0);
    c.fadeInMs = v.getInt("fadeInMs", 0);
    c.fadeOutMs = v.getInt("fadeOutMs", 0);
    c.fadeInCurve = v.getInt("fadeInCurve", 0) == 1 ? FadeCurve::EqualPower : FadeCurve::Linear;
    c.fadeOutCurve = v.getInt("fadeOutCurve", 1) == 1 ? FadeCurve::EqualPower : FadeCurve::Linear;
    return c;
}

json::Value trackToJson(const Track& t) {
    json::Value obj = json::Value::makeObj();
    obj.objVal["id"] = json::Value::makeStr(t.id);
    obj.objVal["name"] = json::Value::makeStr(t.name);
    obj.objVal["order"] = json::Value::makeNum(t.order);
    obj.objVal["volumeDb"] = json::Value::makeNum(t.volumeDb);
    obj.objVal["pan"] = json::Value::makeNum(t.pan);
    obj.objVal["muted"] = json::Value::makeBool(t.muted);
    obj.objVal["solo"] = json::Value::makeBool(t.solo);
    obj.objVal["armed"] = json::Value::makeBool(t.armed);
    obj.objVal["bypassEffects"] = json::Value::makeBool(t.bypassEffects);
    obj.objVal["speedRatio"] = json::Value::makeNum(t.speedRatio);
    obj.objVal["pitchSemitones"] = json::Value::makeNum(t.pitchSemitones);

    json::Value fxs = json::Value::makeArr();
    for (const auto& fx : t.effectChain) fxs.arrVal.push_back(effectToJson(fx));
    obj.objVal["effectChain"] = std::move(fxs);

    json::Value clips = json::Value::makeArr();
    for (const auto& c : t.clips) clips.arrVal.push_back(clipToJson(c));
    obj.objVal["clips"] = std::move(clips);
    return obj;
}

Track trackFromJson(const json::Value& v) {
    Track t;
    t.id = v.getStr("id");
    t.name = v.getStr("name", "Track");
    t.order = static_cast<int32_t>(v.getInt("order", 0));
    t.volumeDb = static_cast<float>(v.getNum("volumeDb", 0.0));
    t.pan = static_cast<float>(v.getNum("pan", 0.0));
    t.muted = v.getBool("muted", false);
    t.solo = v.getBool("solo", false);
    t.armed = v.getBool("armed", false);
    t.bypassEffects = v.getBool("bypassEffects", false);
    t.speedRatio = static_cast<float>(v.getNum("speedRatio", 1.0));
    t.pitchSemitones = static_cast<float>(v.getNum("pitchSemitones", 0.0));

    if (const json::Value* fxs = v.get("effectChain"); fxs && fxs->isArr() && !fxs->arrVal.empty()) {
        t.effectChain.clear();
        for (const auto& fx : fxs->arrVal) {
            t.effectChain.push_back(effectFromJson(fx));
        }
    }
    if (const json::Value* clips = v.get("clips"); clips && clips->isArr()) {
        t.clips.clear();
        for (const auto& c : clips->arrVal) {
            t.clips.push_back(clipFromJson(c));
        }
    }
    return t;
}

json::Value sourceToJson(const Source& s) {
    json::Value obj = json::Value::makeObj();
    obj.objVal["id"] = json::Value::makeStr(s.id);
    obj.objVal["filePath"] = json::Value::makeStr(s.filePath);
    obj.objVal["format"] = json::Value::makeStr(s.format);
    obj.objVal["durationMs"] = json::Value::makeNum(static_cast<double>(s.durationMs));
    obj.objVal["sampleRate"] = json::Value::makeNum(s.sampleRate);
    obj.objVal["channels"] = json::Value::makeNum(s.channels);
    obj.objVal["peakCachePath"] = json::Value::makeStr(s.peakCachePath);
    return obj;
}

Source sourceFromJson(const json::Value& v) {
    Source s;
    s.id = v.getStr("id");
    s.filePath = v.getStr("filePath");
    s.format = v.getStr("format", "wav");
    s.durationMs = v.getInt("durationMs", 0);
    s.sampleRate = static_cast<int32_t>(v.getInt("sampleRate", 44100));
    s.channels = static_cast<int32_t>(v.getInt("channels", 2));
    s.peakCachePath = v.getStr("peakCachePath");
    return s;
}

json::Value editActionToJson(const EditAction& a) {
    json::Value obj = json::Value::makeObj();
    obj.objVal["type"] = json::Value::makeStr(a.type);
    obj.objVal["before"] = json::Value::makeStr(a.beforeJson);
    obj.objVal["after"] = json::Value::makeStr(a.afterJson);
    obj.objVal["timestampMs"] = json::Value::makeNum(static_cast<double>(a.timestampMs));
    return obj;
}

EditAction editActionFromJson(const json::Value& v) {
    EditAction a;
    a.type = v.getStr("type");
    a.beforeJson = v.getStr("before");
    a.afterJson = v.getStr("after");
    a.timestampMs = v.getInt("timestampMs", 0);
    return a;
}

} // namespace

std::string serializeTrackJson(const Track& track) {
    return json::stringify(trackToJson(track));
}

bool deserializeTrackJson(const std::string& jsonText, Track& outTrack, std::string& errOut) {
    json::Value root;
    if (!json::parse(jsonText, root) || !root.isObj()) {
        errOut = "Invalid track JSON.";
        return false;
    }
    outTrack = trackFromJson(root);
    return true;
}

std::string serializeTracksSnapshot(const Project& project) {
    json::Value arr = json::Value::makeArr();
    for (const auto& t : project.tracks) {
        arr.arrVal.push_back(trackToJson(t));
    }
    return json::stringify(arr);
}

bool restoreTracksSnapshot(Project& project, const std::string& jsonText, std::string& errOut) {
    json::Value root;
    if (!json::parse(jsonText, root) || !root.isArr()) {
        errOut = "Invalid tracks snapshot JSON.";
        return false;
    }
    project.tracks.clear();
    for (const auto& t : root.arrVal) {
        if (!t.isObj()) continue;
        project.tracks.push_back(trackFromJson(t));
    }
    return true;
}

std::string serializeProjectJson(const Project& project) {
    json::Value root = json::Value::makeObj();
    root.objVal["id"] = json::Value::makeStr(project.id);
    root.objVal["name"] = json::Value::makeStr(project.name);
    root.objVal["sampleRate"] = json::Value::makeNum(project.sampleRate);
    root.objVal["createdMs"] = json::Value::makeNum(static_cast<double>(project.createdMs));
    root.objVal["modifiedMs"] = json::Value::makeNum(static_cast<double>(project.modifiedMs));
    root.objVal["schemaVersion"] = json::Value::makeNum(project.schemaVersion);
    root.objVal["latencyOffsetMs"] = json::Value::makeNum(project.latencyOffsetMs);

    json::Value sources = json::Value::makeArr();
    for (const auto& s : project.sources) sources.arrVal.push_back(sourceToJson(s));
    root.objVal["sources"] = std::move(sources);

    json::Value tracks = json::Value::makeArr();
    for (const auto& t : project.tracks) tracks.arrVal.push_back(trackToJson(t));
    root.objVal["tracks"] = std::move(tracks);

    json::Value undoArr = json::Value::makeArr();
    for (const auto& a : project.undoStack) undoArr.arrVal.push_back(editActionToJson(a));
    root.objVal["undoStack"] = std::move(undoArr);

    json::Value redoArr = json::Value::makeArr();
    for (const auto& a : project.redoStack) redoArr.arrVal.push_back(editActionToJson(a));
    root.objVal["redoStack"] = std::move(redoArr);

    return json::stringify(root);
}

bool deserializeProjectJson(const std::string& jsonText, Project& outProject, std::string& errOut) {
    json::Value root;
    if (!json::parse(jsonText, root) || !root.isObj()) {
        errOut = "Invalid or corrupted project JSON.";
        return false;
    }

    Project p;
    p.id = root.getStr("id");
    p.name = root.getStr("name", "Untitled Project");
    p.sampleRate = static_cast<int32_t>(root.getInt("sampleRate", 44100));
    p.createdMs = root.getInt("createdMs", 0);
    p.modifiedMs = root.getInt("modifiedMs", 0);
    p.schemaVersion = static_cast<int32_t>(root.getInt("schemaVersion", kSchemaVersion));
    p.latencyOffsetMs = static_cast<int32_t>(root.getInt("latencyOffsetMs", 0));

    if (const json::Value* sources = root.get("sources"); sources && sources->isArr()) {
        for (const auto& s : sources->arrVal) {
            if (s.isObj()) p.sources.push_back(sourceFromJson(s));
        }
    }
    if (const json::Value* tracks = root.get("tracks"); tracks && tracks->isArr()) {
        for (const auto& t : tracks->arrVal) {
            if (t.isObj()) p.tracks.push_back(trackFromJson(t));
        }
    }
    if (const json::Value* undoArr = root.get("undoStack"); undoArr && undoArr->isArr()) {
        for (const auto& a : undoArr->arrVal) {
            if (a.isObj()) p.undoStack.push_back(editActionFromJson(a));
        }
    }
    if (const json::Value* redoArr = root.get("redoStack"); redoArr && redoArr->isArr()) {
        for (const auto& a : redoArr->arrVal) {
            if (a.isObj()) p.redoStack.push_back(editActionFromJson(a));
        }
    }

    outProject = std::move(p);
    return true;
}

bool saveProjectAtomic(const Project& project, const std::string& filePath, std::string& errOut) {
    const std::string data = serializeProjectJson(project);
    const std::string tmpPath = filePath + ".tmp";

    FILE* f = std::fopen(tmpPath.c_str(), "wb");
    if (!f) {
        errOut = "Cannot open temp project file for writing: " + tmpPath;
        return false;
    }
    const bool written = data.empty() || std::fwrite(data.data(), 1, data.size(), f) == data.size();
    const bool flushed = std::fflush(f) == 0;
    const bool closed = std::fclose(f) == 0;

    if (!written || !flushed || !closed) {
        std::remove(tmpPath.c_str());
        errOut = "Failed writing project file atomically.";
        return false;
    }

    std::remove(filePath.c_str());
    if (std::rename(tmpPath.c_str(), filePath.c_str()) != 0) {
        errOut = "Failed finalizing atomic save rename to: " + filePath;
        return false;
    }
    return true;
}

bool loadProjectFile(const std::string& filePath, Project& outProject, std::string& errOut) {
    std::ifstream ifs(filePath, std::ios::in | std::ios::binary);
    if (!ifs) {
        errOut = "Cannot open project file: " + filePath;
        return false;
    }
    std::ostringstream oss;
    oss << ifs.rdbuf();
    return deserializeProjectJson(oss.str(), outProject, errOut);
}

} // namespace soundslice
