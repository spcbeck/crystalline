import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { Document, NodeIO } = require("@gltf-transform/core");

const UNIT_BOX_POS = [
  -0.5, -0.5, 0.5,  0.5, -0.5, 0.5,  0.5,  0.5, 0.5, -0.5,  0.5, 0.5,
   0.5, -0.5,-0.5, -0.5, -0.5,-0.5, -0.5,  0.5,-0.5,  0.5,  0.5,-0.5,
   0.5, -0.5, 0.5,  0.5, -0.5,-0.5,  0.5,  0.5,-0.5,  0.5,  0.5, 0.5,
  -0.5, -0.5,-0.5, -0.5, -0.5, 0.5, -0.5,  0.5, 0.5, -0.5,  0.5,-0.5,
  -0.5,  0.5, 0.5,  0.5,  0.5, 0.5,  0.5,  0.5,-0.5, -0.5,  0.5,-0.5,
  -0.5, -0.5,-0.5,  0.5, -0.5,-0.5,  0.5, -0.5, 0.5, -0.5, -0.5, 0.5,
];

const UNIT_BOX_NORM = [
  0,0,1, 0,0,1, 0,0,1, 0,0,1,
  0,0,-1, 0,0,-1, 0,0,-1, 0,0,-1,
  1,0,0, 1,0,0, 1,0,0, 1,0,0,
  -1,0,0, -1,0,0, -1,0,0, -1,0,0,
  0,1,0, 0,1,0, 0,1,0, 0,1,0,
  0,-1,0, 0,-1,0, 0,-1,0, 0,-1,0,
];

const UNIT_BOX_UV = [
  0,0, 1,0, 1,1, 0,1,
  0,0, 1,0, 1,1, 0,1,
  0,0, 1,0, 1,1, 0,1,
  0,0, 1,0, 1,1, 0,1,
  0,0, 1,0, 1,1, 0,1,
  0,0, 1,0, 1,1, 0,1,
];

const UNIT_BOX_IDX = [
   0, 1, 2,  0, 2, 3,
   4, 5, 6,  4, 6, 7,
   8, 9,10,  8,10,11,
  12,13,14, 12,14,15,
  16,17,18, 16,18,19,
  20,21,22, 20,22,23,
];

function mulberry32(a) {
  return function () {
    let t = (a += 0x6d2b79f5);
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function appendBox(positions, normals, uvs, indices, center, size, rot = null) {
  const baseVert = positions.length / 3;
  for (let i = 0; i < 24; i++) {
    let px = UNIT_BOX_POS[i * 3] * size[0];
    let py = UNIT_BOX_POS[i * 3 + 1] * size[1];
    let pz = UNIT_BOX_POS[i * 3 + 2] * size[2];
    let nx = UNIT_BOX_NORM[i * 3];
    let ny = UNIT_BOX_NORM[i * 3 + 1];
    let nz = UNIT_BOX_NORM[i * 3 + 2];
    if (rot) {
      const rx = rot[0] * px + rot[1] * py + rot[2] * pz;
      const ry = rot[3] * px + rot[4] * py + rot[5] * pz;
      const rz = rot[6] * px + rot[7] * py + rot[8] * pz;
      px = rx; py = ry; pz = rz;
      const rnx = rot[0] * nx + rot[1] * ny + rot[2] * nz;
      const rny = rot[3] * nx + rot[4] * ny + rot[5] * nz;
      const rnz = rot[6] * nx + rot[7] * ny + rot[8] * nz;
      nx = rnx; ny = rny; nz = rnz;
    }
    positions.push(px + center[0], py + center[1], pz + center[2]);
    normals.push(nx, ny, nz);
    uvs.push(UNIT_BOX_UV[i * 2], UNIT_BOX_UV[i * 2 + 1]);
  }
  for (const idx of UNIT_BOX_IDX) {
    indices.push(baseVert + idx);
  }
}

function alignZTo(dx, dy, dz) {
  const len = Math.hypot(dx, dy, dz);
  const zx = dx / len, zy = dy / len, zz = dz / len;
  const up = Math.abs(zy) < 0.99 ? [0, 1, 0] : [1, 0, 0];
  let xx = up[1] * zz - up[2] * zy;
  let xy = up[2] * zx - up[0] * zz;
  let xz = up[0] * zy - up[1] * zx;
  const xlen = Math.hypot(xx, xy, xz);
  xx /= xlen; xy /= xlen; xz /= xlen;
  const yx = zy * xz - zz * xy;
  const yy = zz * xx - zx * xz;
  const yz = zx * xy - zy * xx;
  return [xx, yx, zx, xy, yy, zy, xz, yz, zz];
}

function appendBeam(positions, normals, uvs, indices, p0, p1, radius) {
  const dx = p1[0] - p0[0], dy = p1[1] - p0[1], dz = p1[2] - p0[2];
  const len = Math.hypot(dx, dy, dz);
  if (len < 1e-5) return;
  const mid = [(p0[0] + p1[0]) * 0.5, (p0[1] + p1[1]) * 0.5, (p0[2] + p1[2]) * 0.5];
  const w = radius * 2.0;
  appendBox(positions, normals, uvs, indices, mid, [w, w, len], alignZTo(dx, dy, dz));
}

function buildDoc(kind, seed) {
  const rng = mulberry32(seed);
  const positions = [];
  const normals = [];
  const uvs = [];
  const indices = [];

  if (kind === "truss") {
    const baysX = 4, baysY = 3, baysZ = 4, bay = 4.0, r = 0.14;
    for (let ix = 0; ix <= baysX; ix++) {
      for (let iz = 0; iz <= baysZ; iz++) {
        for (let iy = 0; iy < baysY; iy++) {
          appendBeam(positions, normals, uvs, indices, [ix * bay, iy * bay, iz * bay], [ix * bay, (iy + 1) * bay, iz * bay], r);
        }
      }
    }
    for (let iy = 0; iy <= baysY; iy++) {
      for (let iz = 0; iz <= baysZ; iz++) {
        for (let ix = 0; ix < baysX; ix++) {
          appendBeam(positions, normals, uvs, indices, [ix * bay, iy * bay, iz * bay], [(ix + 1) * bay, iy * bay, iz * bay], r);
        }
      }
      for (let ix = 0; ix <= baysX; ix++) {
        for (let iz = 0; iz < baysZ; iz++) {
          appendBeam(positions, normals, uvs, indices, [ix * bay, iy * bay, iz * bay], [ix * bay, iy * bay, (iz + 1) * bay], r);
        }
      }
    }
    for (let iy = 0; iy < baysY; iy++) {
      for (let ix = 0; ix < baysX; ix++) {
        for (const iz of [0, baysZ]) {
          if (rng() > 0.15) appendBeam(positions, normals, uvs, indices, [ix * bay, iy * bay, iz * bay], [(ix + 1) * bay, (iy + 1) * bay, iz * bay], r * 0.72);
          if (rng() > 0.15) appendBeam(positions, normals, uvs, indices, [(ix + 1) * bay, iy * bay, iz * bay], [ix * bay, (iy + 1) * bay, iz * bay], r * 0.72);
        }
      }
      for (let iz = 0; iz < baysZ; iz++) {
        for (const ix of [0, baysX]) {
          if (rng() > 0.15) appendBeam(positions, normals, uvs, indices, [ix * bay, iy * bay, iz * bay], [ix * bay, (iy + 1) * bay, (iz + 1) * bay], r * 0.72);
          if (rng() > 0.15) appendBeam(positions, normals, uvs, indices, [ix * bay, iy * bay, (iz + 1) * bay], [ix * bay, (iy + 1) * bay, iz * bay], r * 0.72);
        }
      }
    }
    for (let iy = 0; iy <= baysY; iy++) {
      for (const ix of [0, baysX]) {
        for (const iz of [0, baysZ]) {
          appendBox(positions, normals, uvs, indices, [ix * bay, iy * bay, iz * bay], [0.48, 0.48, 0.48]);
        }
      }
    }
    const deckW = baysX * bay, deckD = baysZ * bay * 0.35, cz = baysZ * bay * 0.5;
    for (let iy = 1; iy < baysY; iy++) {
      const y = iy * bay;
      appendBox(positions, normals, uvs, indices, [deckW * 0.5, y + 0.06, cz], [deckW, 0.12, deckD]);
      for (const side of [-1, 1]) {
        const rz = cz + side * (deckD * 0.5 - 0.05);
        appendBeam(positions, normals, uvs, indices, [0, y + 1.0, rz], [deckW, y + 1.0, rz], 0.035);
        appendBeam(positions, normals, uvs, indices, [0, y + 0.52, rz], [deckW, y + 0.52, rz], 0.025);
        for (let ix = 0; ix <= baysX; ix++) {
          appendBeam(positions, normals, uvs, indices, [ix * bay, y + 0.12, rz], [ix * bay, y + 1.02, rz], 0.035);
        }
      }
    }
  } else {
    const width = 10.0, depth = 12.0, stories = 3, sh = 3.2, totalH = stories * sh;
    appendBox(positions, normals, uvs, indices, [0, totalH * 0.5, 0], [width, totalH, depth]);
    for (let s = 0; s < stories; s++) {
      const yb = s * sh;
      appendBox(positions, normals, uvs, indices, [0, yb + 0.08, 0], [width + 0.28, 0.16, depth + 0.28]);
      for (let c = 0; c < 3; c++) {
        const wx = -width * 0.5 + (c + 0.5) * (width / 3.0);
        for (const side of [-1, 1]) {
          if (s === 0 && side < 0 && c === 1) continue;
          const wz = side * (depth * 0.5 + 0.04);
          const wy = yb + sh * 0.55;
          appendBox(positions, normals, uvs, indices, [wx, wy, wz], [1.2, 1.5, 0.10]);
          appendBox(positions, normals, uvs, indices, [wx, wy - 0.78, wz + side * 0.04], [1.36, 0.10, 0.18]);
          appendBox(positions, normals, uvs, indices, [wx, wy + 0.78, wz + side * 0.04], [1.36, 0.10, 0.14]);
          appendBox(positions, normals, uvs, indices, [wx, wy, wz + side * 0.04], [0.07, 1.48, 0.08]);
          appendBox(positions, normals, uvs, indices, [wx, wy, wz + side * 0.04], [1.18, 0.07, 0.08]);
        }
      }
      for (let c = 0; c < 3; c++) {
        const wz = -depth * 0.5 + (c + 0.5) * (depth / 3.0);
        for (const side of [-1, 1]) {
          const wx = side * (width * 0.5 + 0.04);
          const wy = yb + sh * 0.55;
          appendBox(positions, normals, uvs, indices, [wx, wy, wz], [0.10, 1.5, 1.2]);
          appendBox(positions, normals, uvs, indices, [wx + side * 0.04, wy - 0.78, wz], [0.18, 0.10, 1.36]);
          appendBox(positions, normals, uvs, indices, [wx + side * 0.04, wy + 0.78, wz], [0.14, 0.10, 1.36]);
          appendBox(positions, normals, uvs, indices, [wx + side * 0.04, wy, wz], [0.08, 1.48, 0.07]);
          appendBox(positions, normals, uvs, indices, [wx + side * 0.04, wy, wz], [0.08, 0.07, 1.18]);
        }
      }
    }
    appendBox(positions, normals, uvs, indices, [0, 1.15, -depth * 0.5 - 0.05], [1.4, 2.3, 0.12]);
    appendBox(positions, normals, uvs, indices, [0, 2.36, -depth * 0.5 - 0.07], [1.7, 0.14, 0.18]);
    appendBox(positions, normals, uvs, indices, [0, 0.35, -depth * 0.5 - 1.2], [3.8, 0.7, 2.4]);
    appendBox(positions, normals, uvs, indices, [0, 2.9, -depth * 0.5 - 1.2], [4.0, 0.18, 2.6]);
    for (const px of [-1.75, 1.75]) {
      appendBox(positions, normals, uvs, indices, [px, 1.75, -depth * 0.5 - 2.25], [0.18, 2.2, 0.18]);
    }
    for (let step = 0; step < 5; step++) {
      appendBox(positions, normals, uvs, indices, [0, 0.65 - step * 0.14, -depth * 0.5 - 2.4 - step * 0.36], [2.2, 0.14, 0.38]);
    }
    const roofH = 2.4;
    appendBox(positions, normals, uvs, indices, [0, totalH + 0.08, 0], [width + 0.8, 0.16, depth + 0.8]);
    for (let tier = 0; tier < 4; tier++) {
      const t = tier / 4.0;
      appendBox(positions, normals, uvs, indices, [0, totalH + (tier + 0.5) * (roofH / 4.0), 0], [(width + 0.6) * (1 - t * 0.72), roofH / 4.0, (depth + 0.6) * (1 - t * 0.72)]);
    }
    appendBox(positions, normals, uvs, indices, [(rng() - 0.5) * 2.4, totalH + roofH + 0.45, (rng() - 0.5) * 2.4], [1.4, 0.9, 1.4]);
    appendBox(positions, normals, uvs, indices, [-2.2, totalH + 1.1, 1.5], [1.1, 0.7, 0.8]);
  }

  const doc = new Document();
  const buffer = doc.createBuffer();
  const mat = doc.createMaterial("PBRDefault").setBaseColorFactor([0.55, 0.55, 0.58, 1.0]).setRoughnessFactor(0.65).setMetallicFactor(0.3);
  const posAcc = doc.createAccessor().setType("VEC3").setArray(new Float32Array(positions)).setBuffer(buffer);
  const normAcc = doc.createAccessor().setType("VEC3").setArray(new Float32Array(normals)).setBuffer(buffer);
  const uvAcc = doc.createAccessor().setType("VEC2").setArray(new Float32Array(uvs)).setBuffer(buffer);
  const idxAcc = doc.createAccessor().setType("SCALAR").setArray(new Uint32Array(indices)).setBuffer(buffer);
  const prim = doc.createPrimitive().setAttribute("POSITION", posAcc).setAttribute("NORMAL", normAcc).setAttribute("TEXCOORD_0", uvAcc).setIndices(idxAcc).setMaterial(mat);
  const mesh = doc.createMesh(kind).addPrimitive(prim);
  const node = doc.createNode(kind).setMesh(mesh);
  doc.createScene("Scene").addChild(node);
  return doc;
}

async function main() {
  const [, , kind, outPath, varStr = "1", seedStr = "1983"] = process.argv;
  const variations = parseInt(varStr, 10);
  const baseSeed = parseInt(seedStr, 10);
  const io = new NodeIO();

  if (variations <= 1) {
    await io.write(outPath, buildDoc(kind, baseSeed));
  } else {
    fs.mkdirSync(outPath, { recursive: true });
    for (let i = 0; i < variations; i++) {
      await io.write(path.join(outPath, `${kind}_v${String(i + 1).padStart(2, "0")}.glb`), buildDoc(kind, baseSeed + i));
    }
  }
}

main();
