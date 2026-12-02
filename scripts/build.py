#!/usr/bin/env python3
"""Build llm.asm's NASM programs. Called by ASMR's [build] script hook."""

import fcntl
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
INFERENCE = Path("01-qwen3-inference")
BAREMETAL = Path("02-baremetal-os")
TRAINER = Path("03-minigpt-train")
ZERO_APP = Path("06-zero-app-os")
SHARED = Path("shared")

HOST_MATH = ("syscalls", "math", "matmul")
INFERENCE_SHARED = HOST_MATH + ("threads", "tokenizer", "pretok", "transformer")
TRAINER_MODULES = ("sgemm", "kernels", "model", "tui", "main")
OS_MODULES = ("boot", "drivers", "fbcon", "runtime", "smp", "cpupm", "kernel")
ZERO_MODULES = (
    "boot", "avx_asm", "ap_trampoline", "drivers", "sandbox", "uasm", "demos",
    "frame160", "zapp_smp", "zapp_llm", "zapp_ai", "kernel",
)
LINUX_FLAGS = ("--gc-sections", "-s", "-z", "noexecstack", "-z", "noseparate-code")
MULTIBOOT_FLAGS = ("--gc-sections", "-s", "-z", "max-page-size=0x1000", "-z", "noexecstack")


def run(*args, cwd=ROOT, **kwargs):
    subprocess.run(args, cwd=cwd, check=True, **kwargs)


def mtime(path):
    try:
        return path.stat().st_mtime_ns
    except FileNotFoundError:
        return -1


def dependencies(depfile, cwd):
    # Ask NASM for a fixed target name. Its continuation and path escaping
    # follow Make's depfile syntax even though the build does not use Make.
    body = depfile.read_text().replace("\\\n", " ").split(":", 1)[1]
    return [str(cwd / item.replace("$$", "$")) for item in shlex.split(body, comments=False)]


def cached_step(output, command, inputs, *, cwd=ROOT, nasm=False):
    output = output.absolute()
    record = output.with_suffix(output.suffix + ".build.json")
    command = [os.fspath(arg) for arg in command]
    executable = shutil.which(command[0])
    signature = [command, str(cwd), executable, mtime(Path(executable)) if executable else -1]
    try:
        previous = json.loads(record.read_text())
    except (FileNotFoundError, ValueError):
        previous = {}
    if signature == previous.get("signature"):
        stamp = mtime(output)
        newest = [mtime(cwd / item) for item in previous["inputs"]]
        if stamp >= 0 and all(0 <= observed <= stamp for observed in newest):
            return output

    output.parent.mkdir(parents=True, exist_ok=True)
    print(f"Building {output.relative_to(ROOT) if output.is_relative_to(ROOT) else output}", flush=True)
    with TemporaryDirectory(prefix=f".{output.name}.", dir=output.parent) as temp_dir:
        temporary = Path(temp_dir)
        artifact = temporary / output.name
        depfile = temporary / "deps"
        tracking = ("-MD", depfile, "-MT", "deps", "-o") if nasm else ()
        run(*command, *tracking, artifact, cwd=cwd)
        tracked = [str(cwd / item) for item in inputs]
        if nasm:
            tracked.extend(dependencies(depfile, cwd))
        metadata = temporary / record.name
        metadata.write_text(json.dumps({"signature": signature, "inputs": sorted(set(tracked))}) + "\n")
        record.unlink(missing_ok=True)
        artifact.replace(output)
        metadata.replace(record)
    return output


class Build:
    def __init__(self, options):
        self.options = options
        self.output = Path(options.get("BUILD", "build")).resolve()
        self.fast = self.flag("FAST_Q8", "1")
        self.avx1 = self.flag("AVX1")
        self.sse2 = self.flag("SSE2")
        if self.sse2 and self.avx1:
            raise ValueError("choose either AVX1=1 or SSE2=1")
        self.model_arch = options.get("MODEL_ARCH", "qwen3")
        if self.model_arch not in {"qwen3", "qwen35"}:
            raise ValueError("MODEL_ARCH must be qwen3 or qwen35")
        default_ld = "ld.lld" if sys.platform == "darwin" else "ld"
        self.nasm = self.tool("NASM", "nasm")
        self.ld = self.tool("LD", default_ld)
        self.os_ld = self.tool("OS_LD", self.ld[0]) if "OS_LD" in options or "OS_LD" in os.environ else self.ld
        self.objcopy = self.tool("OBJCOPY", "llvm-objcopy" if sys.platform == "darwin" else "objcopy")
        self.python = self.tool("PYTHON", sys.executable)
        self.linux_asm = ("-Ishared/", f"-DFAST_Q8={int(self.fast)}", f"-DAVX1={int(self.avx1)}")

    def flag(self, name, default="0"):
        value = self.options.get(name, default)
        if value not in {"0", "1"}:
            raise ValueError(f"{name} must be 0 or 1")
        return value == "1"

    def tool(self, name, default):
        command = shlex.split(self.options.get(name, os.environ.get(name, default)))
        if not command:
            raise ValueError(f"{name} is empty")
        return command

    def assemble(self, folder, modules, flags, *, object_dir, cwd=ROOT):
        files = []
        for name in modules:
            source = folder / f"{name}.asm"
            output = object_dir / f"{name}.o"
            command = (*self.nasm, "-f", "elf64", *flags, source)
            files.append(cached_step(output, command, (source,), cwd=cwd, nasm=True))
        return files

    def link(self, output, objects, linker, flags, script=None):
        inputs = objects if script is None else [*objects, script]
        return cached_step(output, (*linker, *flags, *objects, "-o"), inputs)

    def inference(self):
        objects = self.assemble(SHARED, INFERENCE_SHARED, self.linux_asm, object_dir=self.output)
        objects += self.assemble(INFERENCE, ("main",), self.linux_asm, object_dir=self.output)
        return self.link(self.output / "asm-llm", objects, self.ld, LINUX_FLAGS)

    def math_test(self, name):
        if name == "test_q4" and (self.avx1 or self.sse2):
            raise ValueError("test-q4 requires AVX2, FMA and F16C")
        objects = self.assemble(SHARED, HOST_MATH, self.linux_asm, object_dir=self.output)
        objects += self.assemble(INFERENCE, (name,), self.linux_asm, object_dir=self.output)
        return self.link(self.output / name, objects, self.ld, LINUX_FLAGS)

    def train(self):
        if self.avx1:
            raise ValueError("the trainer requires AVX2 and FMA")
        objects = self.assemble(SHARED, HOST_MATH[:2], self.linux_asm, object_dir=self.output)
        flags = ("-Ishared/", f"-I{TRAINER}/")
        objects += self.assemble(TRAINER, TRAINER_MODULES, flags, object_dir=self.output / "train")
        return self.link(self.output / "asm-gpt-train", objects, self.ld, LINUX_FLAGS)

    def multiboot(self, name, objects, script, directory):
        flags = ("-m", "elf_x86_64", "-T", script, *MULTIBOOT_FLAGS)
        elf64 = self.link(directory / f"{name}.elf64", objects, self.os_ld, flags, script)
        return cached_step(directory / f"{name}.elf", (*self.objcopy, "-O", "elf32-i386", elf64), (elf64,))

    def os_kernel(self, model_arch):
        qwen35 = model_arch == "qwen35"
        if qwen35 and (self.avx1 or self.sse2):
            raise ValueError("Qwen3.5 requires AVX2 and FMA")
        suffix = "-qwen35" if qwen35 else ""
        object_dir = self.output / f"os{suffix}"
        flags = (
            "-DBARE_METAL", f"-DFAST_Q8={int(self.sse2 or self.fast)}",
            f"-DAVX1={int(self.avx1)}", f"-DSSE2={int(self.sse2)}", "-Ishared/", f"-I{BAREMETAL}/",
        )
        if qwen35:
            flags += ("-DQWEN35=1",)
        matmul = "matmul_sse2" if self.sse2 else "matmul"
        objects = self.assemble(BAREMETAL, OS_MODULES, flags, object_dir=object_dir)
        objects += self.assemble(SHARED, ("math", matmul, "tokenizer", "transformer", "ctxshift"), flags, object_dir=object_dir)
        script = BAREMETAL / "linker.ld"
        elf64 = self.link(object_dir / "asm-llm-os.elf64", objects, self.os_ld,
                          ("-m", "elf_x86_64", "-T", script, *MULTIBOOT_FLAGS), script)
        return cached_step(self.output / f"asm-llm-os{suffix}.elf",
                           (*self.objcopy, "-O", "elf32-i386", elf64), (elf64,))

    def zero_kernel(self):
        directory = self.output / "zero-app-os"
        objects = self.assemble(Path("src"), ZERO_MODULES, ("-Isrc/",), object_dir=directory, cwd=ROOT / ZERO_APP)
        return self.multiboot("zero-app-os", objects, ZERO_APP / "linker.ld", directory)

    def all(self):
        self.inference()
        self.math_test("test_math")
        self.os_kernel("qwen3")
        self.train()
        self.os_kernel("qwen35")
        self.zero_kernel()

    def py(self, script, *args):
        run(*self.python, Path("scripts") / script, *args)

    def verify(self):
        self.all()
        self.test_q4()
        self.py("test_math.py", self.output / "test_math")
        engine = self.output / "asm-llm"
        self.py("test_model_check.py", engine)
        self.py("test_pretok.py", engine)
        trainer = self.output / "asm-gpt-train"
        for name in ("vocab", "checkpoint", "dump_path", "windows"):
            self.py(f"test_train_{name}.py", trainer)

    def test_q4(self):
        self.py("test_q4.py", "--bin", self.math_test("test_q4"))

    def export_check(self):
        self.py("test_export.py", "--work", self.output / "export-test", "--engine", self.inference())

    def isa_check(self):
        if not (self.avx1 or self.sse2):
            raise ValueError("isa-check needs AVX1=1 or SSE2=1")
        kernel = self.os_kernel("qwen3")
        if self.sse2:
            self.py("check_isa.py", "--profile", "sse2", kernel)
        else:
            self.py("check_isa.py", "--profile", "avx1", self.inference(), kernel)

    def inspect(self, output):
        run("file", output)
        run("readelf", "-S", "-l", "-d", output)

    def model(self, model_arch):
        filename = {"qwen3": "qwen3-0.6b-q8_0.asmbin", "qwen35": "qwen35-2b-q8_0-v3.asmbin"}
        return self.options.get("MODEL", f"models/{filename[model_arch]}")

    def os_run(self):
        kernel = self.os_kernel(self.model_arch)
        ram = self.options.get("RAM", "4G" if self.model_arch == "qwen35" else "2G")
        run("qemu-system-x86_64", "-enable-kvm", "-cpu", "host", "-m", ram,
            "-smp", self.options.get("SMP", "16"), "-kernel", kernel,
            "-initrd", self.model(self.model_arch), "-append", self.options.get("CMDLINE", ""), "-nographic")

    def os_iso(self, dual=False):
        arch = "qwen3" if dual else self.model_arch
        kernel = self.os_kernel(arch)
        env = os.environ.copy()
        if dual:
            env["KERNEL2"] = str(self.os_kernel("qwen35"))
            env["MODEL2"] = self.options.get("MODEL2", "models/qwen35-2b-q8_0-v3.asmbin")
        iso = self.output / "asm-llm-os-dual.iso" if dual else kernel.with_suffix(".iso")
        run("bash", "scripts/mkiso.sh", kernel, self.model(arch), iso,
            self.options.get("CMDLINE", ""), env=env)

    def zero_iso(self, full=False):
        kernel = self.zero_kernel()
        model = [self.options.get("MODEL", str(ZERO_APP / "minicpm5-2b-zeroapp-v21-q8_0.zappm"))] if full else []
        run("bash", ZERO_APP / "scripts/mkiso.sh", kernel, kernel.with_suffix(".iso"), *model)

    def zero_run(self, vnc=False):
        kernel = self.zero_kernel()
        display = ("-vnc", self.options.get("VNC", ":1")) if vnc else ("-display", "none")
        run("qemu-system-x86_64", "-enable-kvm", "-cpu", "host", "-m", self.options.get("RAM", "256M"),
            "-smp", "1", "-vga", "std", *display, "-serial", "stdio", "-kernel", kernel,
            "-append", self.options.get("CMDLINE", ""))

    def tasks(self):
        return {
            "all": self.all,
            "inference": self.inference,
            "os": lambda: self.os_kernel(self.model_arch),
            "os-qwen35": lambda: self.os_kernel("qwen35"),
            "train": self.train,
            "zero-app-os": self.zero_kernel,
            "verify": self.verify,
            "test-math": lambda: self.math_test("test_math"),
            "test-q4": self.test_q4,
            "export-check": self.export_check,
            "pretok-check": lambda: self.py("test_pretok.py", self.inference()),
            "isa-check": self.isa_check,
            "check": lambda: self.inspect(self.inference()),
            "os-check": lambda: self.inspect(self.os_kernel(self.model_arch)),
            "train-check": lambda: self.inspect(self.train()),
            "zero-check": lambda: self.inspect(self.zero_kernel()),
            "check-all": self.check_all,
            "os-run": self.os_run,
            "os-iso": self.os_iso,
            "os-iso-dual": lambda: self.os_iso(dual=True),
            "zero-iso": self.zero_iso,
            "zero-iso-full": lambda: self.zero_iso(full=True),
            "zero-run": self.zero_run,
            "zero-vnc": lambda: self.zero_run(vnc=True),
            "zero-test": lambda: run(*self.python, ZERO_APP / "scripts/verify_qemu.py", "--kernel", self.zero_kernel()),
        }

    def check_all(self):
        for output in (self.inference(), self.os_kernel(self.model_arch), self.train()):
            self.inspect(output)


def main(arguments):
    options = {}
    targets = []
    known_options = set("BUILD FAST_Q8 AVX1 SSE2 MODEL_ARCH MODEL MODEL2 RAM SMP CMDLINE VNC NASM LD OS_LD OBJCOPY PYTHON".split())
    for arg in arguments:
        if "=" in arg:
            name, value = arg.split("=", 1)
            if name not in known_options:
                raise ValueError(f"unknown build option {name}")
            options[name] = value
        else:
            targets.append(arg)

    build = Build(options)
    tasks = build.tasks()
    if targets == ["--help"]:
        print("Usage: asmr build [target ...] [KEY=VALUE ...]")
        print("Targets:", " ".join(tasks))
        print("Options:", " ".join(sorted(known_options)))
        return

    targets = targets or ["all"]
    for name in targets:
        if name not in tasks:
            raise ValueError(f"unknown build target {name}; see asmr build --help")

    build.output.mkdir(parents=True, exist_ok=True)
    with (build.output / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for name in targets:
            tasks[name]()


if __name__ == "__main__":
    os.chdir(ROOT)
    try:
        main(sys.argv[1:])
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"llm.asm build: {error}")
