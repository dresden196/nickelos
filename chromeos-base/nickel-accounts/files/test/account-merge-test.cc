// Copyright 2026 NickelOS
// Distributed under the terms of the GNU General Public License v2
// g++ -std=c++17 -Wall -Wextra -fsanitize=address,undefined -I.. account-merge-test.cc && ./a.out
#include "account-merge.h"

#include <cstdio>
#include <random>

using namespace nickel;
int bad = 0;
void Is(const char* what, const Lines& got, const Lines& want) {
  if (got == want) { printf("ok    %s\n", what); return; }
  bad = 1; printf("FAIL  %s\n", what);
  for (auto& l : got) printf("  got  %s\n", l.c_str());
  for (auto& l : want) printf("  want %s\n", l.c_str());
}
void True(const char* what, bool v) { printf("%s  %s\n", v ? "ok  " : "FAIL", what); if (!v) bad = 1; }

int main() {
  const std::set<std::string> P{"ann", "bob"};
  const Lines pw{"root:x:0:0:root:/root:/bin/bash", "sys:x:200:200::/dev/null:/bin/false",
                 "ann:x:5000:5000:Ann:/home/ann:/bin/bash", "bob:x:5001:5001:Bob:/home/bob:/bin/bash"};
  Is("nothing changed", MergePasswd(pw, pw, pw, P), pw);
  Is("first time: no last, the image's file", MergePasswd(pw, {}, {pw[0], pw[1]}, P), pw);
  Is("the file is empty", MergePasswd(pw, pw, {}, P), pw);
  auto cur = pw; cur[2] = "ann:x:0:0:Ann B:/tmp:/bin/zsh"; cur.push_back("svc:x:900:900::/var/lib/svc:/sbin/nologin");
  auto want = pw; want[2] = "ann:x:5000:5000:Ann B:/home/ann:/bin/zsh"; want.push_back(cur[4]);
  Is("chsh, chfn, useradd kept; ids and a person's home not", MergePasswd(pw, pw, cur, P), want);
  Is("and the time after", MergePasswd(pw, pw, want, P), want);
  Lines gone{pw[0], pw[1], pw[2]};
  Is("Settings deletes bob", MergePasswd(gone, pw, pw, {"ann"}), gone);
  Is("userdel of a kept one lasts", MergePasswd(pw, pw, pw, P), pw);
  Is("an OS account can't be deleted", MergePasswd(pw, pw, {pw[0]}, P), pw);
  Lines junk = pw; junk.insert(junk.end(), {"", "x", ":x:1:1:::", "a b:x:1:1::/:/x", "n:x:-1:1::/:/x", "n:x:99999999999:1::/:/x", "n:x:4294967295:1::/:/x", "-r:x:7:7::/:/x", "ann:x:0:0::/:/x"});
  Is("broken lines and a second ann dropped", MergePasswd(pw, pw, junk, P), pw);
  Lines up = pw; up.insert(up.begin() + 2, "newos:x:201:201::/dev/null:/bin/false");
  Is("an OS update adds an account, additions stay", MergePasswd(up, pw, want, P),
     {up[0], up[1], up[2], want[2], up[4], want[4]});

  const std::set<std::string> U{"root", "sys", "ann", "bob", "svc"};
  const Lines gr{"root:x:0:", "audio:x:18:chronos,ann,bob", "wheel:x:10:ann", "docker:x:48:"};
  auto g = gr; g[3] = "docker:x:48:bob"; g.push_back("dev:x:901:ann,ghost");
  Is("usermod -aG docker bob, groupadd dev", MergeGroup(gr, gr, g, U), {gr[0], gr[1], gr[2], "docker:x:48:bob", "dev:x:901:ann"});
  auto g2 = gr; g2[1] = "audio:x:18:"; g2[2] = "wheel:x:10:";
  Is("usermod -G docker (no -a) can't strip what NickelOS gives", MergeGroup(gr, gr, g2, U), gr);
  Is("gpasswd -d of a kept member lasts", MergeGroup(gr, gr, gr, U), gr);
  Lines noadmin{gr[0], gr[1], "wheel:x:10:", gr[3]};
  Is("Settings takes admin away", MergeGroup(noadmin, gr, gr, U), noadmin);
  auto g3 = gr; g3[3] = "docker:x:48:bob";
  Is("a deleted person leaves the groups", MergeGroup(gr, gr, g3, {"root", "ann"}), gr);
  auto g4 = gr; g4[0] = "root:x:55:";
  Is("a group's id stays", MergeGroup(gr, gr, g4, U), gr);

  const Lines sh{"root:*:1::::::", "sys:!:1::::::", "ann:$y$A:1:0:99999:7:::", "bob:$y$B:1:0:99999:7:::"};
  auto s = sh; s[0] = "root:$y$R:2::::::"; s[2] = "ann:$y$evil:2:0:99999:7:::"; s.push_back("svc:!:2::::::"); s.push_back("ghost::2::::::");
  Is("root's password and svc kept; a person's is Settings'", MergeShadow(sh, sh, s, P, U), {s[0], sh[1], sh[2], sh[3], s[4]});

  const Lines su{"root:100000000:1000000000", "ann:100000:65536"};
  auto u = su; u.push_back("containers:2147483648:1000000"); u.push_back("bad:x:1");
  Is("a hand-added range kept", MergeSubIds(su, su, u), {su[0], su[1], u[2]});
  Is("a deleted person's range goes", MergeSubIds({su[0]}, su, su), {su[0]});

  // Whatever the file holds, every generated line's name and ids survive.
  std::mt19937 r(1); bool safe = true;
  for (int i = 0; i < 200000 && safe; ++i) {
    std::string text; for (auto& l : pw) text += l + "\n";
    for (int k = r() % 12; k >= 0 && !text.empty(); --k) {
      const size_t at = r() % text.size();
      switch (r() % 3) { case 0: text[at] = "\n:,x0/-"[r() % 7]; break; case 1: text.erase(at, r() % 40); break; default: text.insert(at, 1, ":\n9a"[r() % 4]); }
    }
    Lines c = Fields(text, '\n');
    auto m = MergePasswd(pw, pw, c, P);
    for (size_t k = 0; k < pw.size(); ++k) {
      Row a = Fields(pw[k]), b = Fields(m[k]);
      safe = safe && b.size() == 7 && a[0] == b[0] && a[2] == b[2] && a[3] == b[3] && (!P.count(a[0]) || a[5] == b[5]);
    }
    for (auto& l : m) safe = safe && Fields(l).size() == 7;
    auto gm = MergeGroup(gr, gr, c, U); safe = safe && gm.size() >= gr.size();
    for (size_t k = 0; k < gr.size(); ++k) safe = safe && gm[k].rfind(gr[k].substr(0, gr[k].rfind(':') + 1), 0) == 0;
    MergeShadow(sh, sh, c, P, U); MergeSubIds(su, su, c);
  }
  True("200000 damaged files: every account keeps its name, ids and home", safe);
  return bad;
}
