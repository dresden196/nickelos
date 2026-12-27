// Copyright 2026 NickelOS
// Distributed under the terms of the GNU General Public License v2
//
// Keeps what others change in /etc/passwd, group, shadow, subuid and subgid
// (useradd, usermod, groupadd, gpasswd, chsh, an editor) when NickelOS writes
// them again.
//
//   gen      what NickelOS makes now: the image's lines, Gentoo's system
//            accounts, the people in Settings > Accounts
//   last     what it made the time before
//   current  the file as it is
//
// What current has and last hadn't is somebody else's: it goes on top of
// gen. Every line of gen is always there, whatever happened to the file, so
// no edit, empty file or lost layer can lock anybody out; what NickelOS gives
// an account (ids, home, password, groups) can't be taken away here either.
#ifndef NICKEL_ACCOUNT_MERGE_H_
#define NICKEL_ACCOUNT_MERGE_H_

#include <algorithm>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace nickel {

using Lines = std::vector<std::string>;
using Row = std::vector<std::string>;

inline Row Fields(const std::string& s, char sep = ':') {
  Row r;
  size_t start = 0, pos;
  while ((pos = s.find(sep, start)) != std::string::npos) {
    r.push_back(s.substr(start, pos - start));
    start = pos + 1;
  }
  r.push_back(s.substr(start));
  return r;
}

inline std::string Join(const Row& r, char sep = ':') {
  std::string s;
  for (size_t i = 0; i < r.size(); ++i) {
    s += (i ? std::string(1, sep) : "") + r[i];
  }
  return s;
}

inline bool IsId(const std::string& s) {
  return !s.empty() && s.size() <= 10 &&
         s.find_first_not_of("0123456789") == std::string::npos &&
         std::stoull(s) < 4294967295ull;
}

// Names useradd would take, and Samba's trailing $.
inline bool IsName(const std::string& s) {
  if (s.empty() || s.size() > 32 || s[0] == '-') {
    return false;
  }
  for (size_t i = 0; i < s.size(); ++i) {
    const char c = s[i];
    if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' ||
          (i && ((c >= '0' && c <= '9') || c == '-' || c == '.' ||
                 (c == '$' && i + 1 == s.size()))))) {
      return false;
    }
  }
  return true;
}

inline std::map<std::string, Row> ByName(const Lines& lines, size_t fields) {
  std::map<std::string, Row> m;
  for (const auto& l : lines) {
    Row r = Fields(l);
    if (r.size() == fields) {
      m.emplace(r[0], r);  // the first of a name counts, as for getpwnam
    }
  }
  return m;
}

// |people|: the accounts of Settings > Accounts, whose home and password are
// NickelOS's.
inline Lines MergePasswd(const Lines& gen,
                         const Lines& last,
                         const Lines& current,
                         const std::set<std::string>& people) {
  const auto was = ByName(last, 7), now = ByName(current, 7),
             ours = ByName(gen, 7);
  Lines out;
  for (const auto& l : gen) {
    Row r = Fields(l);
    if (r.size() == 7 && now.count(r[0]) && was.count(r[0])) {
      const Row &n = now.at(r[0]), &w = was.at(r[0]);
      // Comment, home, shell (chfn, usermod -d, chsh). Never the ids.
      for (size_t f : {4, 5, 6}) {
        if (n[f] != w[f] && (f != 5 || !people.count(r[0])) &&
            (f == 4 || (!n[f].empty() && n[f][0] == '/'))) {
          r[f] = n[f];
        }
      }
    }
    out.push_back(Join(r));
  }
  std::set<std::string> added;
  for (const auto& l : current) {
    const Row r = Fields(l);
    if (r.size() == 7 && IsName(r[0]) && IsId(r[2]) && IsId(r[3]) &&
        !ours.count(r[0]) && !was.count(r[0]) && added.insert(r[0]).second) {
      out.push_back(l);
    }
  }
  return out;
}

// |users|: every name in the merged passwd. Somebody else's member that is
// gone from it (a deleted account) goes from the groups too.
inline Lines MergeGroup(const Lines& gen,
                        const Lines& last,
                        const Lines& current,
                        const std::set<std::string>& users) {
  const auto was = ByName(last, 4), now = ByName(current, 4),
             ours = ByName(gen, 4);
  auto members = [](const std::string& s) {
    return s.empty() ? Row() : Fields(s, ',');
  };
  auto extend = [&](Row* r, const Row& from, const Row& before) {
    Row m = members((*r)[3]);
    for (const auto& u : from) {
      if (users.count(u) &&
          std::find(before.begin(), before.end(), u) == before.end() &&
          std::find(m.begin(), m.end(), u) == m.end()) {
        m.push_back(u);
      }
    }
    (*r)[3] = Join(m, ',');
  };
  Lines out;
  for (const auto& l : gen) {
    Row r = Fields(l);
    if (r.size() == 4 && now.count(r[0]) && was.count(r[0])) {
      extend(&r, members(now.at(r[0])[3]), members(was.at(r[0])[3]));
    }
    out.push_back(Join(r));
  }
  std::set<std::string> added;
  for (const auto& l : current) {
    Row r = Fields(l);
    if (r.size() == 4 && IsName(r[0]) && IsId(r[2]) && !ours.count(r[0]) &&
        !was.count(r[0]) && added.insert(r[0]).second) {
      const Row m = members(r[3]);
      r[3].clear();
      extend(&r, m, {});
      out.push_back(Join(r));
    }
  }
  return out;
}

inline Lines MergeShadow(const Lines& gen,
                         const Lines& last,
                         const Lines& current,
                         const std::set<std::string>& people,
                         const std::set<std::string>& users) {
  const auto was = ByName(last, 9), now = ByName(current, 9),
             ours = ByName(gen, 9);
  Lines out;
  for (const auto& l : gen) {
    const Row r = Fields(l);
    const bool theirs = r.size() == 9 && !people.count(r[0]) &&
                        now.count(r[0]) && was.count(r[0]) &&
                        now.at(r[0]) != was.at(r[0]);
    out.push_back(theirs ? Join(now.at(r[0])) : l);
  }
  std::set<std::string> added;
  for (const auto& l : current) {
    const Row r = Fields(l);
    if (r.size() == 9 && users.count(r[0]) && !ours.count(r[0]) &&
        !was.count(r[0]) && added.insert(r[0]).second) {
      out.push_back(l);
    }
  }
  return out;
}

// subuid, subgid: name:first:count, several lines for a name.
inline Lines MergeSubIds(const Lines& gen,
                         const Lines& last,
                         const Lines& current) {
  Lines out = gen;
  for (const auto& l : current) {
    const Row r = Fields(l);
    if (r.size() == 3 && !r[0].empty() && IsId(r[1]) && IsId(r[2]) &&
        std::find(last.begin(), last.end(), l) == last.end() &&
        std::find(out.begin(), out.end(), l) == out.end()) {
      out.push_back(l);
    }
  }
  return out;
}

}  // namespace nickel

#endif  // NICKEL_ACCOUNT_MERGE_H_
