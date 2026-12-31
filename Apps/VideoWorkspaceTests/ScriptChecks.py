"""Exercise the bundled JavaScript bridge without loading models or starting inference."""
import json
import subprocess
import sys

base = dict(prompt="A", negativePrompt="B", model="example.ckpt", seed=1503,
            width=768, height=1408, steps=8, strength=1, numFrames=56)


def run(source):
    data = json.dumps(dict(source=source, parameters=base))
    proc = subprocess.run([sys.argv[1], "--workspace-script"], input=data,
                          text=True, capture_output=True, timeout=8, check=True)
    return json.loads(proc.stdout)


r = run("console.log(pipeline.prompts.prompt); pipeline.configuration.strength = 0.7")
assert r["plans"] == [dict(base, strength=0.7)] and r["log"].startswith("A"), r
r = run("const c=pipeline.configuration; for(let i=0;i<3;i++){c.seed++; pipeline.run({configuration:c,prompt:'test '+i})}")
assert [p["seed"] for p in r["plans"]] == [1504, 1505, 1506], r
assert r["plans"][2]["prompt"] == "test 2"
assert run("typeof fetch + '/' + typeof require")["log"] == "undefined/undefined"
for code in ["pipeline.run({mask:3})", "pipeline.configuration.steps=1.5",
             "pipeline.downloadBuiltins([])", "canvas.clear()", "let =", "throw Error('test')",
             "for(let i=0;i<33;i++) pipeline.run({})"]:
    r = run(code)
    assert not r["plans"] and r["log"], (code, r)
print("JavaScript console, parameters, multiple plans and unsupported operations OK")
