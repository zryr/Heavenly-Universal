"""Launch a new Lua or Luau VM per step. Only JSON bytes cross the boundary."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent
PRIMARY = "Heavenly-111-222-33.json"
BACKUP = PRIMARY.replace(".json", ".bak.json")
SIM = (ROOT / "AutoWalker.spec.lua").read_text().split("local simulation=[====[", 1)[1].split("]====]", 1)[0]
WALKER = (ROOT.parent / "AutoWalker.lua").read_text()


def literal(value):
    """Encode test data as Lua literals without executing files as code."""
    if isinstance(value, dict):
        return "{" + ",".join(f"[{literal(k)}]={literal(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "{" + ",".join(map(literal, value)) + "}"
    return json.dumps(value, ensure_ascii=False, allow_nan=False)


# Luau CLI lacks file IO. Mock the host's file calls over stdin-free batch
# output. Decode disk data with Python's JSON parser before each VM starts.
# During a VM lifetime cache only deep copies keyed by their actual encoded bytes.
HOST = r'''
local function deep(x)
    if type(x)~="table" then return x end
    assert(not getmetatable(x))
    local t={}
    for k,v in pairs(x) do t[k]=deep(v) end
    return t
end
local function encode(t)
    local kind=type(t)
    if kind=="number" then return string.format("%.17g",t) end
    if kind=="boolean" then return tostring(t) end
    if kind=="string" then
        assert(not t:find("%c"))
        return '"'..t:gsub('([\\"])','\\%1')..'"'
    end
    assert(kind=="table")
    local parts={}
    if #t>0 then
        for i,v in ipairs(t) do parts[i]=encode(v) end
        return "["..table.concat(parts,",").."]"
    end
    for k,v in pairs(t) do parts[#parts+1]=encode(k)..":"..encode(v) end
    table.sort(parts)
    return "{"..table.concat(parts,",").."}"
end
local http={}
function http:JSONEncode(x)
    local s=encode(x)
    cache[s]=deep(x)
    return s
end
function http:JSONDecode(s) return deep(assert(cache[s],"Bad JSON")) end
services.HttpService=http
if persistent then
    function readfile(filename) return assert(files[filename]) end
    function isfile(filename) return files[filename]~=nil end
    function writefile(filename,data)
        files[filename]=broken and "torn" or data
        print("SAVE",filename,files[filename])
    end
end
'''

CREATE = '''
add({name='Base "A"',pos=Vector3.zero})
add({name="Steps",steps={{pos=Vector3.zero,takeoff=true},
    {pos=Vector3.new(6,0,0),jump=true,from=Vector3.zero,interval="3s"}},reverse=true})
V.groups={{name="Loop",id=V.uid(),shuffle=false,items={list[2].id,list[1].id}}}
V.routines={{name="Trip",kind="routine",id=V.uid(),count=2,enabled=true,loop=false,steps={
    {kind="group",ref=V.groups[1].id,delay="2s",enabled=true,failure="Retry"},
    {kind="follow",user=123,continuous=true,delay="1s",enabled=true,failure="Skip"}}}}
local s=V.settings
s.livePath,s.pathJumps,s.pathBand,s.style=true,false,false,"PC"
s.user,s.follow,s.varied,s.nearMin,s.nearMax,s.nearby=123,12,true,8,15,2
V.continuous,human,tweenOn,auto=true,true,false,true
s.scale,s.reduced,s.intensity=110,true,80
s.peopleBias,s.peopleRule,s.peopleRadius,s.peopleMin,s.peopleMax,s.peopleBoost,s.peopleLabels="Fewer","Range",31,1,5,6,true
V.dismissGuide()
V.profileAction("Save as","Trail")
V.profileAction("Autoload")
V.profileAction("Duplicate","Spare")
assert(not V.unsaved())
list[1].name="Uncommitted"
s.style="Mobile"
assert(V.unsaved())
local r={root=root,h=hum,char=char}
local goal=Vector3.new(6,0,0)
V.beginJump(r,goal)
V.endJump(r,"landed",goal)
tick(120)
assert(not V.dirty and V.unsaved() and V.profile=="p2")
'''

CHECK = '''
assert(V.active=="p1" and V.db.guided and not V.unsaved())
assert(not current and not pending and not paused and #list==2)
assert(list[1].name=='Base "A"' and list[2].steps[2].jump and list[2].steps[1].takeoff)
assert(list[2].steps[2].from.X==0 and list[2].steps[2].interval=="3s")
assert(V.groups[1].items[1]==list[2].id and V.groups[1].items[2]==list[1].id)
assert(V.routines[1].steps[1].ref==V.groups[1].id and V.routines[1].steps[2].continuous)
assert(next(V.learned) and not next(http:JSONDecode(V.db.profiles[2].data).learned))
local s=V.settings
assert(s.style=="PC" and s.follow==12 and s.nearby==2 and s.nearMin==8 and s.nearMax==15)
assert(s.user==123 and s.varied and V.continuous and human and not tweenOn and auto)
assert(s.livePath and not s.pathJumps and not s.pathBand and s.reduced and s.scale==110 and s.intensity==80)
assert(s.peopleBias=="Fewer" and s.peopleRule=="Range" and s.peopleRadius==31 and s.peopleMin==1)
assert(s.peopleMax==5 and s.peopleBoost==6 and s.peopleLabels)
assert(V.export()==V.db.profiles[1].data,"normalized workspace differs after boot")
'''


def test(vm):
    def run(body, ids=(111, 222, 33), persistent=True, broken=False):
        files = {p.name: p.read_text() for p in folder.glob("*.json")}
        cache = {}
        for raw in files.values():
            try:
                data = json.loads(raw)
            except ValueError:
                continue
            cache[raw] = data
            for p in data.get("profiles", []):
                cache[p["data"]] = json.loads(p["data"])
        config = f"""
local files,cache={literal(files)},{literal(cache)}
local persistent,broken={literal(persistent)},{literal(broken)}
game.GameId,game.PlaceId,pl.UserId={ids[0]},{ids[1]},{ids[2]}
"""
        script = folder / "instance.lua"
        script.write_text("\n".join([SIM, config, HOST, WALKER, "do", body, "end"]))
        result = subprocess.run([vm, str(script)], text=True, stdout=subprocess.PIPE, check=True)
        for line in result.stdout.splitlines():
            if line.startswith("SAVE\t"):
                _, name, raw = line.split("\t")
                assert name in (PRIMARY, BACKUP)
                if raw != "torn":
                    json.loads(raw)
                (folder / name).write_text(raw)
        return result.stdout

    empty = "assert(not V.active and not V.db.auto and #V.db.profiles==0 and #list==0)"
    with tempfile.TemporaryDirectory() as work:
        folder = Path(work)
        primary, backup = folder / PRIMARY, folder / BACKUP
        run(CREATE)
        good = primary.read_bytes()
        copied = json.loads(good)
        copied["owner"] = "34"
        primary.write_text(json.dumps(copied))
        run('assert(V.storage=="Recovered backup" and V.active=="p1")')
        primary.write_bytes(good)
        for scope in ((112, 222, 33), (111, 223, 33), (111, 222, 34)):
            run(empty, scope)
        run(CHECK + 'list[1].name="Updated" V.profileAction("Update") assert(not V.unsaved())')
        updated = 'assert(V.active=="p1" and list[1].name=="Updated" and not current)'
        run(updated + ' V.profileAction("Autoload")')
        run(updated + ' V.profileAction("Delete")')
        run('assert(not V.active and not V.db.auto and #list==0 and #V.db.profiles==1)')
        primary.write_text("incomplete")
        before = backup.read_bytes()
        run(updated + ' assert(V.storage=="Recovered backup" and not pcall(V.profileAction,"Delete"))', broken=True)
        assert backup.read_bytes() == before
        run(updated)
        backup.write_text("invalid")
        run(empty + ' assert(V.storage:find("session only")) V.profileAction("Save as","Session")')
        assert backup.read_text() == "invalid" and primary.read_text() == "torn"
        legacy = {"scope": "111-222", "version": 1, "points": [{"name": "Old", "pos": [3, 4, 5]}]}
        primary.write_text(json.dumps({
            "version": 2, "scope": "111-222", "serial": 1, "auto": "p1",
            "profiles": [{"id": "p1", "name": "Old", "data": json.dumps(legacy)}],
        }))
        run('''assert(V.active=="p1" and list[1].id=="h1" and list[1].pos.Y==4 and not V.unsaved())
assert(V.settings.style=="Mobile" and V.settings.peopleRule=="Any" and V.settings.shutdown=="Off")
V.profileAction("Update")''')
        run('assert(list[1].name=="Old" and not current and not V.unsaved())')
        raw = run('add({name="Local",pos=Vector3.zero}) print("EXPORT",V.export())', persistent=False)
        exported = raw.split("EXPORT\t")[1].splitlines()[0]
        # The user's copied text is the only transfer between these two sessions.
        (folder / "clipboard.json").write_text(exported)
        run(empty + ''' assert(V.storage:find("Session only"))
V.profileAction("Import","Local",files["clipboard.json"])
V.profileAction("Load")
assert(list[1].name=="Local" and not current and not pending)''', persistent=False)
        print("OK", vm, "fresh-process profile, isolation, update, deletion, recovery, session transfer")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vm", default="lua5.4", help="Lua 5.4 or Luau executable")
    test(parser.parse_args().vm)
