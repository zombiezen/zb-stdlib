-- Copyright 2025 The zb Authors
-- SPDX-License-Identifier: MIT

local bootstrap <const> = import "../../bootstrap/seeds.lua"
local fetchGNU <const> = import "../../fetchgnu.lua"
local strings <const> = import "../../strings.lua"
local systems <const> = import "../../systems.lua"
local tables <const> = import "../../tables.lua"

local module <const> = {}

local tarballArgs <const> = {
  ["4.2.1"] = {
    path = "gcc/gcc-4.2.1/gcc-4.2.1.tar.bz2";
    hash = "sha256:ca0a12695b3bccfa8628509e08cb9ed7d8ed48deff0a299e4cb8de87d2c1fced";
  };
  ["4.7.4"] = {
    path = "gcc/gcc-4.7.4/gcc-4.7.4.tar.bz2";
    hash = "sha256:92e61c6dc3a0a449e62d72a38185fda550168a86702dea07125ebd3ec3996282";
  };
  ["10.4.0"] = {
    path = "gcc/gcc-10.4.0/gcc-10.4.0.tar.xz";
    hash = "sha256:c9297d5bcd7cb43f3dfc2fed5389e948c9312fd962ef6a4ce455cff963ebe4f1";
  };
  ["13.1.0"] = {
    path = "gcc/gcc-13.1.0/gcc-13.1.0.tar.xz";
    hash = "sha256:61d684f0aa5e76ac6585ad8898a2427aade8979ed5e7f85492286c4dfc13ee86";
  };
}

module.tarballs = tables.lazyMap(fetchGNU, tarballArgs)

---@param args {
---makeDerivation: function,
---buildSystem: string,
---version: string,
---gmp: derivation|string,
---mpfr: derivation|string,
---libmpc: derivation|string,
---musl: derivation|string,
---shared: boolean?,
---}
---@return derivation
function module.new(args)
  local src = module.tarballs[args.version]
  if not src then
    error("gcc.new: unsupported version "..args.version)
  end
  local configureFlags = {
    -- TODO(now): Use system arguments for build/host/target.
    "--build=x86_64-unknown-linux-musl",
    "--host=x86_64-unknown-linux-musl",
    "--target=x86_64-unknown-linux-musl",

    "--enable-languages=c,c++",
    "--disable-bootstrap",
    "--disable-multilib",
    "--disable-sjlj-exceptions",
    "--enable-threads=posix",
    "--disable-libsanitizer",
    "--disable-libssp",
    "--disable-libstdcxx-pch",
    "--disable-lto",
    "--with-gmp="..args.gmp,
    "--with-mpfr="..args.mpfr,
    "--with-mpc="..args.libmpc,
    "--with-native-system-header-dir="..strings.makeIncludePath { args.musl },
  }
  if args.shared == false then
    configureFlags[#configureFlags + 1] = "--disable-shared"
    configureFlags[#configureFlags + 1] = "--enable-static"
    -- See https://gcc.gnu.org/bugzilla/show_bug.cgi?id=66955
    configureFlags[#configureFlags + 1] = "--disable-libcc1"
  end
  return args.makeDerivation {
    pname = "gcc";
    version = args.version;
    buildSystem = args.buildSystem;
    src = src;
    configureFlags = configureFlags;
    ZB_BUILD_CORES = 1;
    CFLAGS = { "-D__LITTLE_ENDIAN__" };
    CXXFLAGS = { "-D__LITTLE_ENDIAN__" };
    LDFLAGS_FOR_TARGET = { "-L"..strings.makeLibraryPath { args.musl } };
  }
end

--- Creates a wrapper script that always includes GCC's includes and libraries.
---@param args {
---buildSystem: string,
---targetSystem: string,
---gcc: derivation|string,
---coreutils: derivation|string,
---version: string|nil,
---sh: derivation|string,
---}
---@return derivation
function module.makeWrapper(args)
  local version
  if args.version then
    version = args.version
  else
    local gcc = args.gcc
    if type(gcc) == "string" then
      version = strings.getVersion(gcc:match("/?(.*)$"))
      if version == "" then
        error("makeWrapper: version not specified")
      end
    else
      local v = gcc.version
      if type(v) == "string" then
        version = v
      else
        version = strings.getVersion(gcc)
        if version == "" then
          error("makeWrapper: version not specified")
        end
      end
    end
  end
  local sh = args.sh.."/bin/sh"
  return derivation {
    name = "gcc-"..version;
    pname = "gcc";
    version = version;

    system = args.buildSystem;
    builder = sh;
    args = { path "make-wrapper.sh" };

    template = path "wrapper.sh";
    PATH = strings.makeBinPath {
      args.gcc,
      args.sh,
      args.coreutils,
    };
    gcc = args.gcc;
    targetSystem = args.targetSystem;
    runtimeShell = sh;
  }
end

for system, seeds in pairs(bootstrap) do
  local system <const> = system
  local seeds <const> = seeds
  module[system] = tables.lazyModule {
    bootstrap = function()
      local targetSystem = systems.parse(system)
      targetSystem.env = "musl"
      return module.makeWrapper {
        buildSystem = system;
        targetSystem = tostring(targetSystem);
        gcc = seeds.gcc;
        coreutils = seeds.busybox;
        sh = seeds.busybox;
      }
    end;
    stdenv = function()
      local stdenv <const> = import "../../stdenv/stdenv.lua"
      local gmp <const> = import("../gmp/gmp.lua")[system].stdenv
      local mpfr <const> = import("../mpfr/mpfr.lua")[system].stdenv
      local libmpc <const> = import("../libmpc/libmpc.lua")[system].stdenv
      local musl <const> = import("../musl/musl.lua").new {
        makeDerivation = stdenv.makeBootstrapDerivation;
        buildSystem = system;
        version = "1.2.4";
        shared = false;
      }
      local targetSystem = systems.parse(system)
      targetSystem.env = "musl"
      return module.new {
        makeDerivation = stdenv.makeBootstrapDerivation;
        buildSystem = system;
        targetSystem = tostring(targetSystem);
        version = "10.4.0";
        shared = false;
        gmp = gmp;
        mpfr = mpfr;
        libmpc = libmpc;
        musl = musl;
      }
    end;
  }
end

return module
