#ifndef SOUNDSLICE_JSON_MIN_HPP
#define SOUNDSLICE_JSON_MIN_HPP

#include <cctype>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

namespace soundslice {
namespace json {

struct Value {
    enum class Type { Null, Bool, Number, String, Array, Object };
    Type type = Type::Null;
    bool boolVal = false;
    double numVal = 0.0;
    std::string strVal;
    std::vector<Value> arrVal;
    std::map<std::string, Value> objVal;

    static Value makeNull() { return Value{}; }
    static Value makeBool(bool b) { Value v; v.type = Type::Bool; v.boolVal = b; return v; }
    static Value makeNum(double d) { Value v; v.type = Type::Number; v.numVal = d; return v; }
    static Value makeStr(std::string s) { Value v; v.type = Type::String; v.strVal = std::move(s); return v; }
    static Value makeArr() { Value v; v.type = Type::Array; return v; }
    static Value makeObj() { Value v; v.type = Type::Object; return v; }

    bool isNull() const { return type == Type::Null; }
    bool isBool() const { return type == Type::Bool; }
    bool isNum() const { return type == Type::Number; }
    bool isStr() const { return type == Type::String; }
    bool isArr() const { return type == Type::Array; }
    bool isObj() const { return type == Type::Object; }

    const Value* get(const std::string& key) const {
        if (!isObj()) return nullptr;
        auto it = objVal.find(key);
        return it == objVal.end() ? nullptr : &it->second;
    }

    std::string getStr(const std::string& key, const std::string& def = "") const {
        const Value* v = get(key);
        return (v && v->isStr()) ? v->strVal : def;
    }

    double getNum(const std::string& key, double def = 0.0) const {
        const Value* v = get(key);
        return (v && v->isNum()) ? v->numVal : def;
    }

    int64_t getInt(const std::string& key, int64_t def = 0) const {
        const Value* v = get(key);
        return (v && v->isNum()) ? static_cast<int64_t>(std::llround(v->numVal)) : def;
    }

    bool getBool(const std::string& key, bool def = false) const {
        const Value* v = get(key);
        return (v && v->isBool()) ? v->boolVal : def;
    }
};

inline void appendEscaped(std::string& out, const std::string& s) {
    out.push_back('"');
    for (unsigned char c : s) {
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\b': out += "\\b"; break;
            case '\f': out += "\\f"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", c);
                    out += buf;
                } else {
                    out.push_back(static_cast<char>(c));
                }
        }
    }
    out.push_back('"');
}

inline void stringifyInto(const Value& v, std::string& out) {
    switch (v.type) {
        case Value::Type::Null:
            out += "null";
            break;
        case Value::Type::Bool:
            out += (v.boolVal ? "true" : "false");
            break;
        case Value::Type::Number: {
            if (!std::isfinite(v.numVal)) {
                out += "0";
            } else if (std::floor(v.numVal) == v.numVal && std::fabs(v.numVal) < 9e15) {
                char buf[32];
                std::snprintf(buf, sizeof(buf), "%lld", static_cast<long long>(v.numVal));
                out += buf;
            } else {
                char buf[64];
                std::snprintf(buf, sizeof(buf), "%.6g", v.numVal);
                out += buf;
            }
            break;
        }
        case Value::Type::String:
            appendEscaped(out, v.strVal);
            break;
        case Value::Type::Array:
            out.push_back('[');
            for (size_t i = 0; i < v.arrVal.size(); ++i) {
                if (i > 0) out.push_back(',');
                stringifyInto(v.arrVal[i], out);
            }
            out.push_back(']');
            break;
        case Value::Type::Object: {
            out.push_back('{');
            bool first = true;
            for (const auto& kv : v.objVal) {
                if (!first) out.push_back(',');
                first = false;
                appendEscaped(out, kv.first);
                out.push_back(':');
                stringifyInto(kv.second, out);
            }
            out.push_back('}');
            break;
        }
    }
}

inline std::string stringify(const Value& v) {
    std::string out;
    out.reserve(256);
    stringifyInto(v, out);
    return out;
}

class Parser {
public:
    explicit Parser(const std::string& input) : s_(input) {}

    bool parse(Value& out) {
        skipWs();
        if (!parseValue(out)) return false;
        skipWs();
        return pos_ == s_.size();
    }

private:
    const std::string& s_;
    size_t pos_ = 0;

    void skipWs() {
        while (pos_ < s_.size() && std::isspace(static_cast<unsigned char>(s_[pos_]))) {
            ++pos_;
        }
    }

    bool match(char expected) {
        skipWs();
        if (pos_ < s_.size() && s_[pos_] == expected) {
            ++pos_;
            return true;
        }
        return false;
    }

    bool parseValue(Value& out) {
        skipWs();
        if (pos_ >= s_.size()) return false;
        const char c = s_[pos_];
        if (c == '{') return parseObject(out);
        if (c == '[') return parseArray(out);
        if (c == '"') {
            std::string str;
            if (!parseString(str)) return false;
            out = Value::makeStr(std::move(str));
            return true;
        }
        if (c == 't' && s_.compare(pos_, 4, "true") == 0) {
            pos_ += 4;
            out = Value::makeBool(true);
            return true;
        }
        if (c == 'f' && s_.compare(pos_, 5, "false") == 0) {
            pos_ += 5;
            out = Value::makeBool(false);
            return true;
        }
        if (c == 'n' && s_.compare(pos_, 4, "null") == 0) {
            pos_ += 4;
            out = Value::makeNull();
            return true;
        }
        if (c == '-' || std::isdigit(static_cast<unsigned char>(c))) {
            return parseNumber(out);
        }
        return false;
    }

    bool parseString(std::string& out) {
        if (pos_ >= s_.size() || s_[pos_] != '"') return false;
        ++pos_;
        out.clear();
        while (pos_ < s_.size()) {
            const char c = s_[pos_++];
            if (c == '"') return true;
            if (c == '\\') {
                if (pos_ >= s_.size()) return false;
                const char e = s_[pos_++];
                switch (e) {
                    case '"': out.push_back('"'); break;
                    case '\\': out.push_back('\\'); break;
                    case '/': out.push_back('/'); break;
                    case 'b': out.push_back('\b'); break;
                    case 'f': out.push_back('\f'); break;
                    case 'n': out.push_back('\n'); break;
                    case 'r': out.push_back('\r'); break;
                    case 't': out.push_back('\t'); break;
                    case 'u': {
                        if (pos_ + 4 > s_.size()) return false;
                        unsigned int code = 0;
                        for (int i = 0; i < 4; ++i) {
                            char h = s_[pos_++];
                            code <<= 4;
                            if (h >= '0' && h <= '9') code |= (h - '0');
                            else if (h >= 'a' && h <= 'f') code |= (h - 'a' + 10);
                            else if (h >= 'A' && h <= 'F') code |= (h - 'A' + 10);
                            else return false;
                        }
                        if (code < 0x80) out.push_back(static_cast<char>(code));
                        else out.push_back('?');
                        break;
                    }
                    default:
                        return false;
                }
            } else {
                out.push_back(c);
            }
        }
        return false;
    }

    bool parseNumber(Value& out) {
        const char* start = s_.c_str() + pos_;
        char* end = nullptr;
        const double val = std::strtod(start, &end);
        if (end == start) return false;
        pos_ = static_cast<size_t>(end - s_.c_str());
        out = Value::makeNum(val);
        return true;
    }

    bool parseArray(Value& out) {
        out = Value::makeArr();
        ++pos_; // skip '['
        skipWs();
        if (pos_ < s_.size() && s_[pos_] == ']') {
            ++pos_;
            return true;
        }
        while (pos_ < s_.size()) {
            Value elem;
            if (!parseValue(elem)) return false;
            out.arrVal.push_back(std::move(elem));
            skipWs();
            if (pos_ < s_.size() && s_[pos_] == ',') {
                ++pos_;
                continue;
            }
            if (pos_ < s_.size() && s_[pos_] == ']') {
                ++pos_;
                return true;
            }
            return false;
        }
        return false;
    }

    bool parseObject(Value& out) {
        out = Value::makeObj();
        ++pos_; // skip '{'
        skipWs();
        if (pos_ < s_.size() && s_[pos_] == '}') {
            ++pos_;
            return true;
        }
        while (pos_ < s_.size()) {
            skipWs();
            std::string key;
            if (!parseString(key)) return false;
            if (!match(':')) return false;
            Value val;
            if (!parseValue(val)) return false;
            out.objVal[std::move(key)] = std::move(val);
            skipWs();
            if (pos_ < s_.size() && s_[pos_] == ',') {
                ++pos_;
                continue;
            }
            if (pos_ < s_.size() && s_[pos_] == '}') {
                ++pos_;
                return true;
            }
            return false;
        }
        return false;
    }
};

inline bool parse(const std::string& input, Value& out) {
    Parser p(input);
    return p.parse(out);
}

} // namespace json
} // namespace soundslice

#endif // SOUNDSLICE_JSON_MIN_HPP
