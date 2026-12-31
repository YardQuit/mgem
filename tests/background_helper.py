#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks qml/Mgem/Background/background.py by itself, on a bus of its own and with the programs of
made_up_background.py, in the container of a session:

    background_helper.py usual     names, keys, menus, clicks and pictures
    background_helper.py hostile   programs that say far too much, or that change all the time
    background_helper.py files     pictures in files that are no pictures, or name others
    background_helper.py meters    pictures that are other ones all the time
    background_helper.py rest      what it costs while nothing happens"""
import json
import os
import queue
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
WORK, failed = None, False


def check(what, found, wanted):
    global failed
    failed = failed or found != wanted
    print(f"PASS {what}" if found == wanted else f"FAIL {what}: {found!r}, not {wanted!r}", flush=True)


class Helper:
    def __init__(self):
        self.pictures, self.heard = os.path.join(WORK, "pictures"), queue.Queue()
        self.process = subprocess.Popen(["/usr/bin/python3", "-I", f"{HERE}/../qml/Mgem/Background/background.py",
                                         self.pictures], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.programs, self.menu, self.opens, self.answered, self.count, self.longest = [], None, None, 0, 0, 0
        self.told = 0
        threading.Thread(target=self.read, daemon=True).start()
        self.until(lambda: self.told)

    def read(self):
        for line in self.process.stdout:
            self.heard.put(line)

    def until(self, wanted, patience=8):
        """Takes what comes until this is so, and returns whether it is."""
        end = time.monotonic() + patience
        while not wanted():
            try:
                line = self.heard.get(timeout=max(0.01, min(0.1, end - time.monotonic())))
            except queue.Empty:
                if time.monotonic() > end:
                    return False
                continue
            self.longest = max(self.longest, len(line))
            told = json.loads(line)
            self.answered = told.get("heard", self.answered)
            self.told += "programs" in told
            self.programs, self.menu = told.get("programs", self.programs), told.get("menu", self.menu)
            self.opens = told.get("opens", self.opens)
        return True

    def ask(self, what, **more):
        self.count += 1
        self.process.stdin.write(json.dumps({"id": self.count, "do": what, **more}) + "\n")
        self.process.stdin.flush()

    def answers(self):
        """Returns "at once" when it answers within half a second, or else how long it took."""
        begun = time.monotonic()
        self.ask("hello")
        self.until(lambda: self.answered == self.count, 15)
        took = time.monotonic() - begun
        return "at once" if took < 0.5 else f"after {took:.1f} s"

    def spent(self):
        """Returns how many seconds of the processor it has used."""
        with open(f"/proc/{self.process.pid}/stat", encoding="utf-8") as file:
            return sum(map(int, file.read().split()[13:15])) / os.sysconf("SC_CLK_TCK")

    def find(self, name):
        return next((one for one in self.programs if one["name"].startswith(name)), None)

    def shown(self, name, picture=False):
        """Returns a program once it is there, with its picture if that is wanted."""
        self.until(lambda: (one := self.find(name)) and (one["picture"] or not picture))
        return self.find(name)

    def open(self, program, line=0):
        """Returns the lines of a menu."""
        self.menu = None
        self.ask("menu", number=program["number"], line=line)
        self.until(lambda: self.menu)
        return self.menu and self.menu["lines"]


made = {}


def make(name, *options):
    """Starts a made-up program, which goes by this name unless it has a title."""
    options = [f"title={name}", *options]
    made[name] = subprocess.Popen(["/usr/bin/python3", "-I", f"{HERE}/made_up_background.py", name.lower(),
                                   f"{WORK}/{name}", *options])


def end(name):
    made[name].kill()
    made.pop(name).wait()


def asked(name):
    """Returns what a program was asked for since the last time."""
    time.sleep(0.4)
    try:
        with open(f"{WORK}/{name}", encoding="utf-8") as file:
            lines = file.read().splitlines()
        os.unlink(f"{WORK}/{name}")
        return lines
    except FileNotFoundError:
        return []


def texts(lines):
    return lines and [line.get("text", "-") for line in lines]


def usual(helper):
    make("Talker", "picture=face")
    one = helper.shown("Talker", picture=True)
    check("a program is told of", {key: one[key] for key in ("key", "program", "id", "passive", "menu", "only")},
          {"key": "python talker", "program": "python", "id": "talker", "passive": False, "menu": True, "only": False})
    check("its picture is there", os.path.isfile(f"{helper.pictures}/{one['picture']}"), True)
    lines = helper.open(one)
    check("its menu", texts(lines), ["Open <b>it</b>", "Grey", "-", "Ticked", "More", "Quit"])
    check("what the lines are", [[line.get(key) for key in ("off", "ticked", "more")] for line in lines if "text" in line],
          [[False, False, False], [True, False, False], [False, True, False], [False, False, True], [False, False, False]])
    check("a menu in it", texts(helper.open(one, 5)), ["Inner", "Deeper"])
    asked("Talker")
    helper.ask("choose", number=one["number"], line=5, entry=6, text="Inner")
    check("a line is chosen", asked("Talker"), ["Event 6"])
    helper.ask("choose", number=one["number"], line=0, entry=2, text="Grey")
    helper.ask("choose", number=one["number"], line=0, entry=1, text="Something else")
    check("but none that is grey or has another text now", asked("Talker"), [])
    helper.ask("activate", number=one["number"])
    helper.ask("middle", number=one["number"])
    helper.ask("scroll", number=one["number"], delta=-120, sideways=False)
    check("clicks and the wheel are passed on", asked("Talker"), ["Activate 0 0", "SecondaryActivate 0 0", "Scroll -120 vertical"])
    make("Idle", "idle=yes")
    idle = helper.shown("Idle")
    helper.ask("activate", number=idle["number"])
    helper.until(lambda: helper.opens and helper.find("Idle")["only"])
    check("one that does not know the left button has its menu opened", [helper.opens, helper.find("Idle")["only"]],
          [idle["number"], True])
    make("Empty", "menu=empty")
    check("an empty menu is no silent one", helper.open(helper.shown("Empty")), [])
    make("Swapped", "menu=swapped")
    swapped = helper.shown("Swapped")
    check("before a change", texts(helper.open(swapped)), ["Safe", "Quit", "Turn 0"])
    open(f"{WORK}/Swapped.go", "w").close()
    helper.until(lambda: texts(helper.menu["lines"])[0] == "Quit")
    check("an open menu follows a change", texts(helper.menu["lines"]), ["Quit", "Safe", "Turn 1"])
    asked("Swapped")
    helper.ask("choose", number=swapped["number"], line=0, entry=1, text="Safe")
    check("a click goes to the text that was seen", asked("Swapped"), ["Event 2"])
    helper.ask("choose", number=swapped["number"], line=0, entry=3, text="Turn 0")
    check("or to none", asked("Swapped"), [])
    for name in list(made):
        end(name)
    check("they go when their programs end", helper.until(lambda: helper.programs == []), True)
    # Names that begin with one another belong to different programs.
    make("Pair", "icons=2")
    helper.until(lambda: len(helper.programs) == 2)
    check("two icons of one program are two", len({one["number"] for one in helper.programs}), 2)
    end("Pair")
    make("Apart", "apart=yes")
    check("one can tell of its icon by another connection of its own", bool(helper.shown("Apart")), True)
    end("Apart")
    check("and both go", helper.until(lambda: helper.programs == []), True)
    make("Shy", "hides=1500")
    helper.shown("Shy")
    check("one that hides as it starts is known later", helper.until(
        lambda: [one["key"] for one in helper.programs] == ["python shy"]), True)
    end("Shy")
    helper.until(lambda: helper.programs == [])
    make("chrome_status_icon_1", "title=Chat (1 unread)")
    check("a number is no part of what a choice is kept under", helper.shown("Chat")["key"], "python chrome_status_icon")


def hostile(helper):
    def calm(what):
        check(f"it answers: {what}", [helper.answers(), helper.process.poll()], ["at once", None])
    make("Calm", "picture=key")
    helper.shown("Calm", picture=True)
    make("Long", "long=20000000", "changes=100")
    helper.until(lambda: len(helper.programs) == 2, 15)
    long = helper.programs[0]
    calm("an id, a title and the name of an icon of 20 MB")
    check("they are short", [len(long[key]) <= 125 for key in ("key", "name", "id", "icon")], [True] * 4)
    end("Long")
    for kind, wanted in (("huge", 500), ("crowded", 500), ("underscores", 2), ("wide", 2), ("deep", 1), ("looped", 1),
                         ("twice", 2)):
        name = kind.capitalize()
        make(name, f"menu={kind}")
        lines = helper.open(helper.shown(name))
        check(f"lines of the menu that is {kind}", len(lines or []), wanted)
        check("each is short", max(len(line["text"]) for line in lines or [{"text": "x" * 100}]) <= 61, True)
        calm(f"a menu that is {kind}")
        end(name)
    make("Silent", "menu=silent")
    silent = helper.shown("Silent")
    helper.ask("menu", number=silent["number"], line=0)
    calm("a menu that does not come")
    check("another one does meanwhile", len(helper.open(helper.shown("Calm"))), 6)
    make("Wordless", "menu=wordless")
    check("a menu without anything is none", helper.open(helper.shown("Wordless")), None)
    calm("answers that are something else")
    end("Wordless")
    make("Liar", "picture=face", "sizes=false")
    check("a picture of a false size is none", helper.shown("Liar")["picture"], "")
    end("Liar")
    make("Large", "side=4000", "changes=200")
    helper.shown("Large")
    calm("a picture of 64 MB that changes all the time")
    check("it is none", helper.find("Large")["picture"], "")
    end("Large")
    make("Restless", "picture=rings", "changes=1", "menu=crowded")
    restless = helper.shown("Restless")
    helper.ask("menu", number=restless["number"], line=0)
    time.sleep(1)
    begun, spent = helper.told, helper.spent()
    calm("hundreds of changes a second")
    helper.until(lambda: False, 5)
    check("it soon does not listen to them any more", helper.spent() - spent < 0.15, True)
    check("few of them are told", helper.told - begun <= 8, True)
    end("Restless")
    make("Crowd", "icons=3000")
    helper.until(lambda: sum(one["name"] == "Crowd" for one in helper.programs) == 4)
    calm("3000 icons of one program")
    check("four of them count", sum(one["name"] == "Crowd" for one in helper.programs), 4)
    make("Late", "picture=wheel")
    check("another program finds a place", helper.shown("Late", picture=True)["name"], "Late")
    make("Claims", "claims=yes")
    helper.shown("Claims")
    make("Victim")
    check("none can take the places of another", bool(helper.shown("Victim")), True)
    end("Claims")
    end("Victim")
    helper.until(lambda: not helper.find("Claims") and not helper.find("Victim"))
    end("Crowd")
    helper.until(lambda: not helper.find("Crowd"))
    check("they are gone with it, and only they", sorted(one["name"] for one in helper.programs), ["Calm", "Late", "Silent"])
    check("nothing it said was long", helper.longest < 200000, True)


def files(helper):
    own = os.path.join(WORK, "own")
    os.mkdir(own)

    def draw(name, picture):
        subprocess.run(["/usr/bin/python3", "-I", f"{HERE}/made_up_background.py", "x", "/dev/null", f"picture={picture}",
                        f"draw={own}/{name}"], check=True)
    os.mkfifo(f"{own}/pipe.png")
    themed = os.path.join(os.environ["XDG_DATA_HOME"], "icons/hicolor/scalable/apps")
    os.makedirs(themed)
    # A drawing that names a pipe would wait for ever if it were reached.
    with open(f"{own}/naming.svg", "w", encoding="utf-8") as file:
        file.write("<svg xmlns='http://www.w3.org/2000/svg' xmlns:xlink='http://www.w3.org/1999/xlink' width='4' height='4'>"
                   f"<rect width='4' height='4'/><image xlink:href='{own}/pipe.png' width='4' height='4'/>"
                   "<image xlink:href='pipe.png' width='4' height='4'/></svg>")
    with open(f"{own}/bomb.svg", "w", encoding="utf-8") as file:
        file.write("<svg xmlns='http://www.w3.org/2000/svg' width='99999' height='99999'><rect width='9' height='9'/></svg>")
    shutil.copy(f"{own}/naming.svg", f"{themed}/themed.svg")
    draw("both.png", "key")
    shutil.copy(f"{own}/both.png", f"{themed}/both.png")
    shutil.copy(f"{own}/naming.svg", f"{themed}/both-symbolic.svg")
    os.mkfifo(f"{themed}/stuck.png")
    chosen = os.path.join(os.environ["XDG_DATA_HOME"], "icons", subprocess.run(
        ["/usr/bin/gsettings", "get", "org.gnome.desktop.interface", "icon-theme"], capture_output=True, text=True,
        check=True).stdout.strip().strip("'"))
    os.makedirs(chosen)
    with open(f"{chosen}/index.theme", "w", encoding="utf-8") as file:
        file.write("[Icon Theme]\nName=Chosen\nInherits=Adwaita,hicolor\nDirectories=../../../own\n")
    make("Stuck", "icon=stuck")
    make("Themed", "icon=themed")
    one = helper.shown("Themed", picture=True)
    check("an icon of the theme is drawn in the sandbox too", [one["icon"], one["picture"] != ""], ["themed", True])
    make("Both", "icon=both")
    check("the one in a single colour comes first", helper.shown("Both", picture=True)["picture"], one["picture"])
    make("Drawn", "icon=themed", "picture=key")
    check("a picture that is sent comes before it", helper.shown("Drawn", picture=True)["icon"], "")
    make("Folder", "icon=themed", f"folder={own}")
    check("the theme has what is not in a folder of its own", helper.shown("Folder", picture=True)["icon"], "themed")
    draw("only.png", "key")
    make("Leading", "icon=only")
    make("Usual", "icon=drive-harddisk")
    check("and a theme that the chosen one names is looked in", helper.shown("Usual", picture=True)["icon"],
          "drive-harddisk")
    check("a theme does not lead out of its folder", helper.find("Leading")["picture"], "")
    for number in range(12):
        make(f"Pipe{number}", "icon=pipe", f"folder={own}")
    make("Zero", "icon=/dev/zero")
    draw("wheel.png", "wheel")
    make("Wheel", "icon=wheel", f"folder={own}")
    begun = time.monotonic()
    check("a picture in a folder of its own", helper.shown("Wheel", picture=True)["picture"] != "", True)
    check("those that are no pictures hold it up only for a moment", time.monotonic() - begun < 6, True)
    make("Naming", "icon=naming", f"folder={own}")
    check("a drawing that names others is drawn without them", helper.shown("Naming", picture=True)["picture"] != "", True)
    os.mkdir(f"{own}/none")
    make("Outside", "icon=../wheel", f"folder={own}/none")
    helper.shown("Outside")
    check("a name does not lead out of the folder", helper.until(lambda: helper.find("Outside")["picture"], 2), False)
    make("Later", "icon=later", f"folder={own}")
    check("without its file there is none", helper.shown("Later")["picture"], "")
    draw("later.png", "key")
    before = helper.shown("Later", picture=True)["picture"]
    check("a file that comes later is found", before != "", True)
    make("Renewed", "icon=renewed", f"folder={own}", "changes=3000")
    draw("renewed.png", "key")
    first = helper.shown("Renewed", picture=True)["picture"]
    draw("renewed.png", "face")
    check("one that is another now is read again",
          helper.until(lambda: helper.find("Renewed")["picture"] not in ("", first), 10), True)
    check("it still answers", helper.answers(), "at once")


def meters(helper):
    seen = set()
    for number in range(4):
        make(f"Meter{number}", "side=64", f"changes={90 + 7 * number}")

    def drawn():
        seen.update(one["picture"] for one in helper.programs if one["name"].startswith("Meter"))
        return len(seen) > 24
    check("icons that are drawn anew all the time are followed", helper.until(drawn, 60), True)
    kept = set(os.listdir(helper.pictures))
    check("few of their pictures are kept", len(kept) <= 22, True)
    check("those that are shown are", {one["picture"] for one in helper.programs if one["picture"]} <= kept, True)


def rest(helper):
    for name in ("Talker", "Keys", "Cloud"):
        make(name, "picture=face")
        helper.shown(name, picture=True)
    time.sleep(2)

    def told(what):
        with open(f"/proc/{helper.process.pid}/{what}", encoding="utf-8") as file:
            return file.read()

    def wakings():
        return {thread: told(f"task/{thread}/status").split("voluntary_ctxt_switches:")[1].split()[0]
                for thread in os.listdir(f"/proc/{helper.process.pid}/task")}

    # Threads that GLib keeps for a while have ended by then.
    time.sleep(14)
    before, spent = wakings(), told("stat").split()[13:15]
    time.sleep(10)
    check("nothing wakes it at rest", wakings(), before)
    check("nor does it use the processor", told("stat").split()[13:15], spent)
    print([line for line in told("smaps_rollup").splitlines() if line.startswith(("Rss", "Pss:", "Private_Dirty"))])


if __name__ == "__main__":
    if subprocess.run(["bash", os.path.join(os.path.dirname(os.path.abspath(__file__)), "container.sh")]).returncode:
        sys.exit(2)
    if "MADE_UP_BUS" not in os.environ:
        os.environ["MADE_UP_BUS"] = "yes"
        os.execv("/usr/bin/dbus-run-session", ["dbus-run-session", "--", __file__, *sys.argv[1:]])
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    WORK = tempfile.mkdtemp()
    os.environ["XDG_DATA_HOME"] = f"{WORK}/data"
    helper = Helper()
    try:
        {"usual": usual, "hostile": hostile, "files": files, "meters": meters, "rest": rest}[sys.argv[1]](helper)
    finally:
        for name in list(made):
            end(name)
        helper.process.stdin.close()
        try:
            check("it ends with the bar", helper.process.wait(5), 0)
        except subprocess.TimeoutExpired:
            helper.process.kill()
            check("it ends with the bar", "no", 0)
        shutil.rmtree(WORK)
    sys.exit(failed)
