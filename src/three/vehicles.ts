import * as THREE from 'three';
import type { VehiclePreset } from '../game/nairobiMap';
import type { TrafficArchetype } from '../game/traffic';
import type { NairobiTexturePack } from './textures';

export interface PlayerVehicleRig {
  root: THREE.Group;
  bodyGroup: THREE.Group;
  frontLeftSteer: THREE.Group;
  frontRightSteer: THREE.Group;
  wheelSpinGroups: THREE.Group[];
  brakeLightsMat: THREE.MeshStandardMaterial;
  boostFlameLeft: THREE.Mesh;
  boostFlameRight: THREE.Mesh;
}

export interface RivalVehicleRig {
  root: THREE.Group;
  wheelSpinGroups: THREE.Group[];
  brakeLightsMat: THREE.MeshStandardMaterial;
  boostFlameLeft: THREE.Mesh;
  boostFlameRight: THREE.Mesh;
}

export interface TrafficVehicleRig {
  root: THREE.Group;
  wheelSpinGroups: THREE.Group[];
  wheelRadius: number;
  brakeMat: THREE.MeshStandardMaterial;
  leftBlinkerMat: THREE.MeshStandardMaterial;
  rightBlinkerMat: THREE.MeshStandardMaterial;
}

export interface GhostVehicleRig {
  root: THREE.Group;
  haloMesh: THREE.Mesh;
  haloMat: THREE.MeshBasicMaterial;
  wheelSpinGroups: THREE.Group[];
}

function toHexCss(colorNum: number): string {
  return '#' + colorNum.toString(16).padStart(6, '0');
}

function deriveRaceNumber(plateText: string, fallback: string): string {
  const digits = plateText.replace(/\D/g, '');
  if (digits.length >= 2) return digits.slice(0, 2);
  return fallback;
}

/**
 * Curved Lathe tire geometry (revolving in X-Y around Y, then rotated to wheel X-axis)
 * so rubber shoulders look rounded and sculpted rather than sharp-edged tin cans.
 */
function createRoundedTireGeometry(radius: number, width: number): THREE.LatheGeometry {
  const hw = width * 0.5;
  const rInner = radius * 0.63;
  const rMid = radius * 0.91;
  const pts: THREE.Vector2[] = [
    new THREE.Vector2(rInner, -hw * 0.88),
    new THREE.Vector2(rMid, -hw),
    new THREE.Vector2(radius, -hw * 0.72),
    new THREE.Vector2(radius, hw * 0.72),
    new THREE.Vector2(rMid, hw),
    new THREE.Vector2(rInner, hw * 0.88),
  ];
  const geo = new THREE.LatheGeometry(pts, 24);
  geo.rotateZ(Math.PI / 2);
  return geo;
}

/**
 * Forged Split-5-Y Motorsport Alloy Wheel with curved rubber shoulder,
 * inner dark barrel, ventilated brake rotor disc, 6-piston caliper & center-lock nut.
 */
function createAlloyWheel(
  radius: number,
  width: number,
  isLeftSide: boolean,
  tireMat: THREE.Material,
  rimMat: THREE.Material,
  barrelMat: THREE.Material,
  caliperMat: THREE.Material,
  rotorMat: THREE.Material | null,
  hubAccentMat: THREE.Material,
): { steerOrMount: THREE.Group; spinGroup: THREE.Group } {
  const mount = new THREE.Group();
  const spinGroup = new THREE.Group();
  mount.add(spinGroup);

  const sideSign = isLeftSide ? -1 : 1;

  // 1. Sculpted rounded semi-slick rubber tire
  const tireGeo = createRoundedTireGeometry(radius, width);
  const tire = new THREE.Mesh(tireGeo, tireMat);
  tire.castShadow = true;
  spinGroup.add(tire);

  // 2. Deep dark forged wheel barrel + outer machined lip ring
  const barrelGeo = new THREE.CylinderGeometry(radius * 0.65, radius * 0.65, width * 0.92, 20, 1, true);
  barrelGeo.rotateZ(Math.PI / 2);
  const barrel = new THREE.Mesh(barrelGeo, barrelMat);
  spinGroup.add(barrel);

  const lipGeo = new THREE.TorusGeometry(radius * 0.635, radius * 0.042, 8, 24);
  lipGeo.rotateY(Math.PI / 2);
  const lip = new THREE.Mesh(lipGeo, rimMat);
  lip.position.x = sideSign * (width * 0.44);
  spinGroup.add(lip);

  // 3. 5 Split-Y Alloy Spokes (10 thin crisp angled metallic ribs) + Centerlock Hub
  const armLen = radius * 0.61;
  const spokeGeo = new THREE.BoxGeometry(width * 0.16, armLen, radius * 0.075);
  const hubRingGeo = new THREE.CylinderGeometry(radius * 0.2, radius * 0.22, width * 0.26, 16);
  hubRingGeo.rotateZ(Math.PI / 2);
  const hubMesh = new THREE.Mesh(hubRingGeo, rimMat);
  hubMesh.position.x = sideSign * (width * 0.34);
  spinGroup.add(hubMesh);

  const lockNutGeo = new THREE.CylinderGeometry(radius * 0.095, radius * 0.11, width * 0.14, 6);
  lockNutGeo.rotateZ(Math.PI / 2);
  const lockNut = new THREE.Mesh(lockNutGeo, hubAccentMat);
  lockNut.position.x = sideSign * (width * 0.43);
  spinGroup.add(lockNut);

  for (let s = 0; s < 5; s++) {
    const baseAngle = (s / 5) * Math.PI * 2;
    for (const spread of [-0.15, 0.15]) {
      const a = baseAngle + spread;
      const spoke = new THREE.Mesh(spokeGeo, rimMat);
      spoke.position.set(
        sideSign * (width * 0.37),
        Math.cos(a) * (armLen * 0.52),
        Math.sin(a) * (armLen * 0.52),
      );
      spoke.rotation.x = a;
      spinGroup.add(spoke);
    }
  }

  // 4. Slotted Brake Rotor (rotates with wheel) & Stationary 6-Piston Caliper inside Mount
  if (rotorMat) {
    const rotorGeo = new THREE.CylinderGeometry(radius * 0.52, radius * 0.52, 0.032, 20);
    rotorGeo.rotateZ(Math.PI / 2);
    const rotor = new THREE.Mesh(rotorGeo, rotorMat);
    rotor.position.x = sideSign * (width * 0.1);
    spinGroup.add(rotor);
  }

  const caliper = new THREE.Mesh(
    new THREE.BoxGeometry(width * 0.34, radius * 0.42, radius * 0.26),
    caliperMat,
  );
  caliper.position.set(sideSign * (width * 0.12), radius * 0.16, radius * 0.28);
  mount.add(caliper);

  return { steerOrMount: mount, spinGroup };
}

function createSimpleWheel(radius: number, width: number, tireMat: THREE.Material, rimMat: THREE.Material): THREE.Group {
  const g = new THREE.Group();
  const tireGeo = createRoundedTireGeometry(radius, width);
  const tire = new THREE.Mesh(tireGeo, tireMat);
  tire.castShadow = true;
  g.add(tire);

  const rimGeo = new THREE.CylinderGeometry(radius * 0.61, radius * 0.61, width + 0.02, 16);
  rimGeo.rotateZ(Math.PI / 2);
  const rim = new THREE.Mesh(rimGeo, rimMat);
  g.add(rim);

  const spokeGeo = new THREE.BoxGeometry(width + 0.035, radius * 1.12, radius * 0.12);
  for (let s = 0; s < 3; s++) {
    const sp = new THREE.Mesh(spokeGeo, rimMat);
    sp.rotation.x = (s * Math.PI) / 3;
    g.add(sp);
  }
  return g;
}

function addContactShadow(parent: THREE.Group, w: number, l: number, tex: THREE.Texture): void {
  const geo = new THREE.PlaneGeometry(w, l);
  geo.rotateX(-Math.PI / 2);
  const mat = new THREE.MeshBasicMaterial({
    map: tex,
    transparent: true,
    opacity: 0.68,
    depthWrite: false,
  });
  const shadow = new THREE.Mesh(geo, mat);
  shadow.position.y = 0.02;
  parent.add(shadow);
}

/**
 * Adds multi-element recessed LED DRL headlight pods + quad rear LED brake/tail array.
 */
function addRacingLightClusters(
  parent: THREE.Group,
  headlightMat: THREE.Material,
  drlMat: THREE.Material,
  brakeLightsMat: THREE.Material,
  trimMat: THREE.Material,
  plateMat: THREE.Material,
  options: { frontZ: number; frontY: number; rearZ: number; rearY: number; spanX: number; plateY: number },
): void {
  // Front recessed headlight buckets + dual projector lenses + L-shaped DRL light blades
  for (const side of [-1, 1]) {
    const podX = side * options.spanX;
    const bucket = new THREE.Mesh(new THREE.BoxGeometry(0.46, 0.15, 0.12), trimMat);
    bucket.position.set(podX, options.frontY, options.frontZ + 0.02);
    bucket.rotation.y = side * -0.14;
    parent.add(bucket);

    for (const lensOffset of [-0.1, 0.1]) {
      const lens = new THREE.Mesh(new THREE.BoxGeometry(0.14, 0.075, 0.06), headlightMat);
      lens.position.set(podX + lensOffset, options.frontY + 0.015, options.frontZ - 0.035);
      lens.rotation.y = side * -0.14;
      parent.add(lens);
    }

    const drlBlade = new THREE.Mesh(new THREE.BoxGeometry(0.44, 0.032, 0.06), drlMat);
    drlBlade.position.set(podX, options.frontY - 0.048, options.frontZ - 0.038);
    drlBlade.rotation.y = side * -0.14;
    parent.add(drlBlade);
  }

  // Rear recessed black fascia + sculpted outer LED blades + center strip + FIA rain/brake beacon
  const rearFascia = new THREE.Mesh(
    new THREE.BoxGeometry(options.spanX * 2 + 0.56, 0.24, 0.07),
    trimMat,
  );
  rearFascia.position.set(0, options.rearY, options.rearZ - 0.01);
  parent.add(rearFascia);

  for (const side of [-1, 1]) {
    const outerBlade = new THREE.Mesh(new THREE.BoxGeometry(0.44, 0.12, 0.06), brakeLightsMat);
    outerBlade.position.set(side * (options.spanX - 0.02), options.rearY + 0.02, options.rearZ + 0.025);
    parent.add(outerBlade);

    const innerBlade = new THREE.Mesh(new THREE.BoxGeometry(0.24, 0.075, 0.05), brakeLightsMat);
    innerBlade.position.set(side * (options.spanX - 0.38), options.rearY + 0.02, options.rearZ + 0.022);
    parent.add(innerBlade);
  }

  // Thin center glowing tail light bridge
  const centerBridge = new THREE.Mesh(new THREE.BoxGeometry(options.spanX * 1.1, 0.04, 0.05), brakeLightsMat);
  centerBridge.position.set(0, options.rearY + 0.035, options.rearZ + 0.02);
  parent.add(centerBridge);

  // FIA-style center diffuser rain/brake lamp
  const rainLamp = new THREE.Mesh(new THREE.BoxGeometry(0.11, 0.11, 0.06), brakeLightsMat);
  rainLamp.position.set(0, 0.30, options.rearZ + 0.04);
  parent.add(rainLamp);

  // Kenyan license plate cleanly inset
  const plate = new THREE.Mesh(new THREE.PlaneGeometry(0.58, 0.14), plateMat);
  plate.position.set(0, options.plateY, options.rearZ + 0.05);
  parent.add(plate);
}

/**
 * Sculpted GT3 / Rally Spec Coupe Architecture:
 * Replaces single boxy extrusions with a 3-layer tapered body:
 * 1) Muscular lower wedge speedform + wide curved fender haunches & carbon skirts
 * 2) Narrowed swept-back optical polycarbonate canopy & roof scoop
 * 3) Swan-neck cambered airfoil GT wing, multi-fin Venturi diffuser & twin exhausts
 * Local forward = -Z.
 */
function buildSculptedCoupeParts(
  bodyGroup: THREE.Group,
  paintMat: THREE.Material,
  accentMat: THREE.Material,
  glassMat: THREE.Material,
  carbonMat: THREE.Material,
  trimMat: THREE.Material,
  chromeMat: THREE.Material,
  roundelMat?: THREE.Material,
  isGhost = false,
): void {
  // 1. Sleek Lower Body Chassis Spine (tapered nose wedge, low waistline, raised rear deck)
  const lowerShape = new THREE.Shape();
  lowerShape.moveTo(-2.26, 0.24);
  lowerShape.lineTo(-2.34, 0.44); // Low splitter nose
  lowerShape.lineTo(-2.14, 0.65); // Sloped bumper chamfer
  lowerShape.lineTo(-1.35, 0.84); // Contoured hood line
  lowerShape.lineTo(-0.85, 0.90); // Cowl base
  lowerShape.lineTo(1.12, 0.96);  // Side beltline rising toward haunch
  lowerShape.lineTo(1.88, 0.96);  // Rear ducktail lip
  lowerShape.lineTo(2.26, 0.86);  // Kammback tail upper
  lowerShape.lineTo(2.29, 0.36);  // Vertical rear fascia
  lowerShape.lineTo(1.94, 0.22);
  lowerShape.lineTo(-1.94, 0.22);
  lowerShape.closePath();

  const lowerGeo = new THREE.ExtrudeGeometry(lowerShape, {
    depth: 1.54,
    bevelEnabled: true,
    bevelThickness: 0.11,
    bevelSize: 0.075,
    bevelSegments: 3,
  });
  lowerGeo.rotateY(-Math.PI / 2);
  lowerGeo.translate(0.77, 0, 0);
  const lowerHull = new THREE.Mesh(lowerGeo, paintMat);
  lowerHull.castShadow = !isGhost;
  bodyGroup.add(lowerHull);

  // Sculpted Hood Power-Bulge & Recessed Carbon Heat-Extractor Vent
  const hoodBulge = new THREE.Mesh(new THREE.BoxGeometry(0.72, 0.045, 0.92), paintMat);
  hoodBulge.position.set(0, 0.805, -1.42);
  hoodBulge.rotation.x = -0.15;
  bodyGroup.add(hoodBulge);

  const hoodVent = new THREE.Mesh(new THREE.BoxGeometry(0.52, 0.032, 0.34), carbonMat);
  hoodVent.position.set(0, 0.835, -1.36);
  hoodVent.rotation.x = -0.15;
  bodyGroup.add(hoodVent);

  // 2. Sculpted Swept-Back Tapered Cockpit Canopy (inboard of wide shoulder haunches!)
  const canopyShape = new THREE.Shape();
  canopyShape.moveTo(-0.98, 0.86);
  canopyShape.lineTo(-0.26, 1.29); // Fast raked windshield
  canopyShape.lineTo(0.68, 1.30);  // Aerodynamic roof curve
  canopyShape.lineTo(1.68, 0.95);  // Swept fastback rear louvre line
  canopyShape.closePath();

  const canopyGeo = new THREE.ExtrudeGeometry(canopyShape, {
    depth: 1.28,
    bevelEnabled: true,
    bevelThickness: 0.07,
    bevelSize: 0.05,
    bevelSegments: 2,
  });
  canopyGeo.rotateY(-Math.PI / 2);
  canopyGeo.translate(0.64, 0.01, 0);
  const greenhouse = new THREE.Mesh(canopyGeo, glassMat);
  bodyGroup.add(greenhouse);

  // Painted Roof Panel + Dual Carbon Roof Intake Scoop + Shark-Fin Antenna
  const roofCap = new THREE.Mesh(new THREE.BoxGeometry(1.16, 0.055, 0.94), paintMat);
  roofCap.position.set(0, 1.36, 0.24);
  bodyGroup.add(roofCap);

  const roofScoop = new THREE.Mesh(new THREE.BoxGeometry(0.32, 0.09, 0.42), carbonMat);
  roofScoop.position.set(0, 1.41, 0.08);
  bodyGroup.add(roofScoop);

  const fin = new THREE.Mesh(new THREE.BoxGeometry(0.035, 0.11, 0.22), carbonMat);
  fin.position.set(0, 1.43, 0.62);
  bodyGroup.add(fin);

  // Painted A-pillars & C-pillars flush along windshield and fastback deck
  for (const side of [-1, 1]) {
    const aPillar = new THREE.Mesh(new THREE.BoxGeometry(0.065, 0.06, 0.80), paintMat);
    aPillar.position.set(side * 0.62, 1.11, -0.60);
    aPillar.rotation.x = -0.53;
    aPillar.rotation.z = side * -0.06;
    bodyGroup.add(aPillar);

    const cPillar = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.065, 0.96), paintMat);
    cPillar.position.set(side * 0.63, 1.15, 1.16);
    cPillar.rotation.x = 0.34;
    cPillar.rotation.z = side * 0.06;
    bodyGroup.add(cPillar);
  }

  // 3. Flared Muscular Wheel-Arch Overfenders (Rounded Cylindrical Shoulder Blisters + Dark Arch Liners)
  const flareGeo = new THREE.CylinderGeometry(0.56, 0.56, 0.26, 18, 1, false, 0, Math.PI);
  flareGeo.rotateZ(Math.PI / 2);
  flareGeo.rotateX(-Math.PI / 2); // Arch crest faces +Y
  const wellGeo = new THREE.CylinderGeometry(0.47, 0.47, 0.34, 16, 1, false, 0, Math.PI);
  wellGeo.rotateZ(Math.PI / 2);
  wellGeo.rotateX(-Math.PI / 2);

  for (const [fx, fz] of [
    [-0.92, -1.36],
    [0.92, -1.36],
    [-0.94, 1.36],
    [0.94, 1.36],
  ]) {
    const flare = new THREE.Mesh(flareGeo, paintMat);
    flare.position.set(fx, 0.44, fz);
    flare.castShadow = !isGhost;
    bodyGroup.add(flare);

    const well = new THREE.Mesh(wellGeo, trimMat);
    well.position.set(fx * 0.84, 0.42, fz);
    bodyGroup.add(well);
  }

  // Sculpted Side Haunch Shoulder & Carbon Door Intake Vents
  for (const side of [-1, 1]) {
    const flank = new THREE.Mesh(new THREE.BoxGeometry(0.16, 0.44, 1.72), paintMat);
    flank.position.set(side * 0.88, 0.54, 0.04);
    bodyGroup.add(flank);

    const intakeSlot = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.24, 0.34), trimMat);
    intakeSlot.position.set(side * 0.965, 0.56, 0.72);
    intakeSlot.rotation.y = side * -0.1;
    bodyGroup.add(intakeSlot);

    // Carbon Side Skirts with Accent Pinstripe Blade
    const skirt = new THREE.Mesh(new THREE.BoxGeometry(0.18, 0.09, 2.04), carbonMat);
    skirt.position.set(side * 0.96, 0.25, 0);
    bodyGroup.add(skirt);

    const skirtPin = new THREE.Mesh(new THREE.BoxGeometry(0.04, 0.03, 1.98), accentMat);
    skirtPin.position.set(side * 1.055, 0.25, 0);
    bodyGroup.add(skirtPin);

    // Sleek Aero Mirror on Angled Stalk
    const mirrorStalk = new THREE.Mesh(new THREE.BoxGeometry(0.16, 0.04, 0.05), carbonMat);
    mirrorStalk.position.set(side * 0.86, 0.92, -0.66);
    mirrorStalk.rotation.z = side * 0.25;
    const mirrorPod = new THREE.Mesh(new THREE.BoxGeometry(0.22, 0.09, 0.14), carbonMat);
    mirrorPod.position.set(side * 1.00, 0.96, -0.66);
    bodyGroup.add(mirrorStalk, mirrorPod);

    // Front Bumper Dive-Plane Aero Canards
    const canard = new THREE.Mesh(new THREE.BoxGeometry(0.16, 0.035, 0.32), carbonMat);
    canard.position.set(side * 1.00, 0.43, -2.02);
    canard.rotation.z = side * -0.22;
    bodyGroup.add(canard);

    // Door Racing Number Roundels
    if (roundelMat) {
      const doorDecal = new THREE.Mesh(new THREE.PlaneGeometry(0.46, 0.46), roundelMat);
      doorDecal.position.set(side * 0.97, 0.58, -0.14);
      doorDecal.rotation.y = side < 0 ? -Math.PI / 2 : Math.PI / 2;
      bodyGroup.add(doorDecal);
    }
  }

  // Hood Racing Number Roundel + Twin Tapered Racing Stripes
  if (roundelMat) {
    const hoodDecal = new THREE.Mesh(new THREE.PlaneGeometry(0.44, 0.44), roundelMat);
    hoodDecal.position.set(0, 0.785, -1.78);
    hoodDecal.rotation.x = -Math.PI / 2 - 0.18;
    bodyGroup.add(hoodDecal);
  }

  for (const sx of [-0.19, 0.19]) {
    const hoodStripe = new THREE.Mesh(new THREE.BoxGeometry(0.13, 0.014, 0.90), accentMat);
    hoodStripe.position.set(sx, 0.835, -1.42);
    hoodStripe.rotation.x = -0.15;
    bodyGroup.add(hoodStripe);

    const roofStripe = new THREE.Mesh(new THREE.BoxGeometry(0.13, 0.018, 0.92), accentMat);
    roofStripe.position.set(sx, 1.395, 0.24);
    bodyGroup.add(roofStripe);
  }

  // 4. Aggressive Carbon Front Splitter + Lip Pinstripe + Mesh Grille + Anodized Tow Hook
  const splitter = new THREE.Mesh(new THREE.BoxGeometry(2.08, 0.055, 0.46), carbonMat);
  splitter.position.set(0, 0.23, -2.22);
  bodyGroup.add(splitter);

  const lipBlade = new THREE.Mesh(new THREE.BoxGeometry(2.04, 0.025, 0.06), accentMat);
  lipBlade.position.set(0, 0.235, -2.44);
  bodyGroup.add(lipBlade);

  const grille = new THREE.Mesh(new THREE.BoxGeometry(1.18, 0.22, 0.1), trimMat);
  grille.position.set(0, 0.39, -2.30);
  bodyGroup.add(grille);

  const towHook = new THREE.Mesh(new THREE.TorusGeometry(0.055, 0.016, 6, 14), accentMat);
  towHook.rotation.x = Math.PI / 2;
  towHook.position.set(0.54, 0.26, -2.43);
  bodyGroup.add(towHook);

  // 5. Multi-Fin Carbon Venturi Rear Diffuser + Quad Exhaust Tips
  const diffuser = new THREE.Mesh(new THREE.BoxGeometry(1.66, 0.16, 0.28), carbonMat);
  diffuser.position.set(0, 0.28, 2.26);
  bodyGroup.add(diffuser);

  for (const fx of [-0.46, -0.18, 0.18, 0.46]) {
    const finStrake = new THREE.Mesh(new THREE.BoxGeometry(0.035, 0.18, 0.32), carbonMat);
    finStrake.position.set(fx, 0.26, 2.28);
    bodyGroup.add(finStrake);
  }

  const pipeGeo = new THREE.CylinderGeometry(0.072, 0.078, 0.24, 12);
  pipeGeo.rotateX(Math.PI / 2);
  const boreGeo = new THREE.CylinderGeometry(0.052, 0.052, 0.25, 10);
  boreGeo.rotateX(Math.PI / 2);
  for (const px of [-0.66, -0.49, 0.49, 0.66]) {
    const pipe = new THREE.Mesh(pipeGeo, chromeMat);
    pipe.position.set(px, 0.28, 2.36);
    const bore = new THREE.Mesh(boreGeo, trimMat);
    bore.position.set(px, 0.28, 2.368);
    bodyGroup.add(pipe, bore);
  }

  // 6. Sculpted Cambered Airfoil Carbon GT Rear Wing + Swan-Neck Uprights
  const wingShape = new THREE.Shape();
  wingShape.moveTo(-0.22, 0.02);
  wingShape.lineTo(0.18, 0.06);
  wingShape.lineTo(0.24, 0.03);
  wingShape.lineTo(0.14, 0.0);
  wingShape.lineTo(-0.20, -0.01);
  wingShape.closePath();

  const wingGeo = new THREE.ExtrudeGeometry(wingShape, {
    depth: 1.98,
    bevelEnabled: false,
  });
  wingGeo.rotateY(-Math.PI / 2);
  wingGeo.translate(0.99, 1.24, 2.06);
  const wing = new THREE.Mesh(wingGeo, carbonMat);
  wing.castShadow = !isGhost;
  bodyGroup.add(wing);

  // Upper wing trim strip + sculpted endplates
  const wingTip = new THREE.Mesh(new THREE.BoxGeometry(1.98, 0.022, 0.06), accentMat);
  wingTip.position.set(0, 1.28, 2.26);
  bodyGroup.add(wingTip);

  for (const side of [-1, 1]) {
    const pylon = new THREE.Mesh(new THREE.BoxGeometry(0.045, 0.36, 0.16), chromeMat);
    pylon.position.set(side * 0.56, 1.07, 1.98);
    pylon.rotation.x = 0.24;
    const endplate = new THREE.Mesh(new THREE.BoxGeometry(0.038, 0.25, 0.52), accentMat);
    endplate.position.set(side * 1.0, 1.25, 2.08);
    bodyGroup.add(pylon, endplate);
  }
}

/**
 * Builds the player's multi-part sculpted 3D Nairobi racer.
 * Local forward direction = -Z. Bottom-center grounded at y = 0.
 */
export function buildPlayerVehicle(
  preset: VehiclePreset,
  textures: NairobiTexturePack,
): PlayerVehicleRig {
  const root = new THREE.Group();
  const bodyGroup = new THREE.Group();
  root.add(bodyGroup);

  addContactShadow(root, 3.3, 5.7, textures.contactShadowMap);

  const paintMat = new THREE.MeshPhysicalMaterial({
    color: preset.primaryColor,
    roughness: 0.16,
    metalness: 0.62,
    clearcoat: 1.0,
    clearcoatRoughness: 0.05,
    envMapIntensity: 1.35,
  });

  const accentMat = new THREE.MeshPhysicalMaterial({
    color: preset.accentColor,
    roughness: 0.24,
    metalness: 0.58,
    clearcoat: 0.85,
  });

  const carbonMat = new THREE.MeshPhysicalMaterial({
    map: textures.carbonMap,
    color: 0xffffff,
    roughness: 0.34,
    metalness: 0.28,
    clearcoat: 0.72,
    clearcoatRoughness: 0.18,
  });

  const cabinGlassMat = new THREE.MeshPhysicalMaterial({
    color: 0x08101c,
    roughness: 0.04,
    metalness: 0.92,
    clearcoat: 1.0,
    clearcoatRoughness: 0.03,
    envMapIntensity: 1.5,
  });

  const trimMat = new THREE.MeshStandardMaterial({
    color: 0x13161b,
    roughness: 0.78,
    metalness: 0.18,
  });

  const tireMat = new THREE.MeshStandardMaterial({
    color: 0x141517,
    bumpMap: textures.tireTreadBump,
    bumpScale: 0.025,
    roughness: 0.86,
    metalness: 0.06,
  });

  const barrelMat = new THREE.MeshStandardMaterial({
    color: 0x1e242c,
    roughness: 0.42,
    metalness: 0.75,
  });

  const rimMat = new THREE.MeshStandardMaterial({
    color: 0xe5e7eb,
    roughness: 0.15,
    metalness: 0.94,
  });

  const rotorMat = new THREE.MeshStandardMaterial({
    map: textures.brakeRotorMap,
    color: 0xffffff,
    roughness: 0.25,
    metalness: 0.88,
  });

  const caliperMat = new THREE.MeshStandardMaterial({
    color: preset.id === 'nganya' ? 0xfacc15 : 0xef4444,
    roughness: 0.28,
    metalness: 0.48,
  });

  const headlightMat = new THREE.MeshStandardMaterial({
    color: 0xffffff,
    emissive: 0xfef9c3,
    emissiveIntensity: 2.3,
    roughness: 0.06,
  });

  const drlMat = new THREE.MeshStandardMaterial({
    color: 0xffffff,
    emissive: 0xe0f2fe,
    emissiveIntensity: 2.0,
    roughness: 0.08,
  });

  const brakeLightsMat = new THREE.MeshStandardMaterial({
    color: 0x991b1b,
    emissive: 0xef4444,
    emissiveIntensity: 0.95,
    roughness: 0.14,
  });

  const plateMat = new THREE.MeshStandardMaterial({
    map: textures.makeLicensePlate(preset.plate),
    roughness: 0.36,
    metalness: 0.12,
  });

  const roundelMat = new THREE.MeshStandardMaterial({
    map: textures.makeNumberRoundel(preset.id === 'nganya' ? '01' : preset.id === 'safari' ? '04' : '01', toHexCss(preset.accentColor)),
    transparent: true,
    roughness: 0.22,
    metalness: 0.25,
    polygonOffset: true,
    polygonOffsetFactor: -1,
    polygonOffsetUnits: -1,
  });

  if (preset.id === 'nganya') {
    // Widebody Sculpted Nairobi Nganya Street Racer
    const matatuMat = new THREE.MeshPhysicalMaterial({
      map: textures.matatuLiveries[0],
      color: 0xffffff,
      roughness: 0.18,
      metalness: 0.32,
      clearcoat: 0.95,
      clearcoatRoughness: 0.06,
    });
    const vanShape = new THREE.Shape();
    vanShape.moveTo(-2.34, 0.26);
    vanShape.lineTo(-2.40, 0.88);
    vanShape.lineTo(-2.06, 1.80);
    vanShape.lineTo(2.12, 1.84);
    vanShape.lineTo(2.34, 1.66);
    vanShape.lineTo(2.36, 0.30);
    vanShape.closePath();
    const vanGeo = new THREE.ExtrudeGeometry(vanShape, {
      depth: 1.76,
      bevelEnabled: true,
      bevelThickness: 0.09,
      bevelSize: 0.07,
      bevelSegments: 2,
    });
    vanGeo.rotateY(-Math.PI / 2);
    vanGeo.translate(0.88, 0, 0);
    const hull = new THREE.Mesh(vanGeo, matatuMat);
    hull.castShadow = true;
    bodyGroup.add(hull);

    // Widebody Fender Flares + Carbon Skirts
    const flareGeo = new THREE.CylinderGeometry(0.56, 0.56, 0.24, 16, 1, false, 0, Math.PI);
    flareGeo.rotateZ(Math.PI / 2);
    flareGeo.rotateX(-Math.PI / 2);
    for (const [fx, fz] of [
      [-0.96, -1.36],
      [0.96, -1.36],
      [-0.96, 1.36],
      [0.96, 1.36],
    ]) {
      const fl = new THREE.Mesh(flareGeo, carbonMat);
      fl.position.set(fx, 0.44, fz);
      bodyGroup.add(fl);
    }

    const windshield = new THREE.Mesh(new THREE.BoxGeometry(1.68, 0.70, 0.10), cabinGlassMat);
    windshield.position.set(0, 1.39, -2.23);
    windshield.rotation.x = 0.34;
    bodyGroup.add(windshield);

    const splitter = new THREE.Mesh(new THREE.BoxGeometry(2.14, 0.08, 0.42), carbonMat);
    splitter.position.set(0, 0.23, -2.38);
    bodyGroup.add(splitter);

    const roofCap = new THREE.Mesh(new THREE.BoxGeometry(1.78, 0.14, 3.96), accentMat);
    roofCap.position.set(0, 1.94, 0.10);
    bodyGroup.add(roofCap);

    // Forward LED lightbar + twin-plane roof GT wing + quad exhausts
    const ledBar = new THREE.Mesh(new THREE.BoxGeometry(1.36, 0.08, 0.12), headlightMat);
    ledBar.position.set(0, 2.02, -1.86);
    bodyGroup.add(ledBar);

    const rearWing = new THREE.Mesh(new THREE.BoxGeometry(2.08, 0.07, 0.46), carbonMat);
    rearWing.position.set(0, 2.18, 2.12);
    bodyGroup.add(rearWing);

    const diffuser = new THREE.Mesh(new THREE.BoxGeometry(1.74, 0.16, 0.26), carbonMat);
    diffuser.position.set(0, 0.28, 2.34);
    bodyGroup.add(diffuser);

    const pipeGeo = new THREE.CylinderGeometry(0.075, 0.075, 0.24, 10);
    pipeGeo.rotateX(Math.PI / 2);
    for (const px of [-0.64, -0.46, 0.46, 0.64]) {
      const p = new THREE.Mesh(pipeGeo, rimMat);
      p.position.set(px, 0.28, 2.42);
      bodyGroup.add(p);
    }

    addRacingLightClusters(bodyGroup, headlightMat, drlMat, brakeLightsMat, trimMat, plateMat, {
      frontZ: -2.42,
      frontY: 0.68,
      rearZ: 2.38,
      rearY: 0.78,
      spanX: 0.68,
      plateY: 0.52,
    });
  } else if (preset.id === 'safari') {
    // Sculpted Dakar / Savannah V8 Interceptor SUV
    const suvShape = new THREE.Shape();
    suvShape.moveTo(-2.26, 0.34);
    suvShape.lineTo(-2.32, 0.82);
    suvShape.lineTo(-1.35, 1.04);
    suvShape.lineTo(-0.78, 1.70);
    suvShape.lineTo(1.80, 1.70);
    suvShape.lineTo(2.22, 0.96);
    suvShape.lineTo(2.24, 0.36);
    suvShape.closePath();

    const suvGeo = new THREE.ExtrudeGeometry(suvShape, {
      depth: 1.72,
      bevelEnabled: true,
      bevelThickness: 0.09,
      bevelSize: 0.07,
      bevelSegments: 2,
    });
    suvGeo.rotateY(-Math.PI / 2);
    suvGeo.translate(0.86, 0, 0);
    const suvBody = new THREE.Mesh(suvGeo, paintMat);
    suvBody.castShadow = true;
    bodyGroup.add(suvBody);

    const glassBand = new THREE.Mesh(new THREE.BoxGeometry(1.54, 0.52, 2.52), cabinGlassMat);
    glassBand.position.set(0, 1.38, 0.32);
    bodyGroup.add(glassBand);

    const rack = new THREE.Mesh(new THREE.BoxGeometry(1.58, 0.11, 2.15), carbonMat);
    rack.position.set(0, 1.84, 0.42);
    bodyGroup.add(rack);

    // Safari roof LED rally lightbar & front tubular bull-bar with twin spotlamps
    const roofLed = new THREE.Mesh(new THREE.BoxGeometry(1.32, 0.09, 0.12), headlightMat);
    roofLed.position.set(0, 1.88, -0.70);
    bodyGroup.add(roofLed);

    const bullBar = new THREE.Mesh(new THREE.BoxGeometry(1.66, 0.38, 0.16), rimMat);
    bullBar.position.set(0, 0.62, -2.42);
    bodyGroup.add(bullBar);

    for (const sx of [-0.36, 0.36]) {
      const spot = new THREE.Mesh(new THREE.CylinderGeometry(0.11, 0.11, 0.09, 12), headlightMat);
      spot.rotation.x = Math.PI / 2;
      spot.position.set(sx, 0.86, -2.42);
      bodyGroup.add(spot);
    }

    // Off-road flared arch cladding + A-pillar snorkel + rear spare wheel
    const archGeo = new THREE.CylinderGeometry(0.58, 0.58, 0.24, 16, 1, false, 0, Math.PI);
    archGeo.rotateZ(Math.PI / 2);
    archGeo.rotateX(-Math.PI / 2);
    for (const [fx, fz] of [
      [-0.95, -1.36],
      [0.95, -1.36],
      [-0.95, 1.36],
      [0.95, 1.36],
    ]) {
      const ar = new THREE.Mesh(archGeo, trimMat);
      ar.position.set(fx, 0.48, fz);
      bodyGroup.add(ar);
    }

    const snorkel = new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.72, 0.10), trimMat);
    snorkel.position.set(0.92, 1.35, -0.84);
    snorkel.rotation.x = 0.28;
    bodyGroup.add(snorkel);

    const spareTire = new THREE.Mesh(createRoundedTireGeometry(0.38, 0.22), tireMat);
    spareTire.rotation.y = Math.PI / 2;
    spareTire.position.set(0, 1.04, 2.38);
    const spareHub = new THREE.Mesh(new THREE.CylinderGeometry(0.22, 0.22, 0.24, 14), rimMat);
    spareHub.rotation.x = Math.PI / 2;
    spareHub.position.set(0, 1.04, 2.38);
    bodyGroup.add(spareTire, spareHub);

    for (const side of [-1, 1]) {
      const doorDecal = new THREE.Mesh(new THREE.PlaneGeometry(0.46, 0.46), roundelMat);
      doorDecal.position.set(side * 0.96, 0.76, -0.10);
      doorDecal.rotation.y = side < 0 ? -Math.PI / 2 : Math.PI / 2;
      bodyGroup.add(doorDecal);
    }

    addRacingLightClusters(bodyGroup, headlightMat, drlMat, brakeLightsMat, trimMat, plateMat, {
      frontZ: -2.35,
      frontY: 0.72,
      rearZ: 2.28,
      rearY: 0.72,
      spanX: 0.64,
      plateY: 0.48,
    });
  } else {
    // Sculpted Twin-Turbo Safari Rally GT3 Coupe
    buildSculptedCoupeParts(
      bodyGroup,
      paintMat,
      accentMat,
      cabinGlassMat,
      carbonMat,
      trimMat,
      rimMat,
      roundelMat,
      false,
    );
    addRacingLightClusters(bodyGroup, headlightMat, drlMat, brakeLightsMat, trimMat, plateMat, {
      frontZ: -2.32,
      frontY: 0.56,
      rearZ: 2.31,
      rearY: 0.72,
      spanX: 0.66,
      plateY: 0.48,
    });
  }

  // Twin Nitro Boost Flame Jets (outer sapphire plasma cone + bright white-gold inner core)
  const flameGeo = new THREE.ConeGeometry(0.15, 0.95, 10);
  flameGeo.rotateX(Math.PI / 2);
  const flameMat = new THREE.MeshBasicMaterial({
    color: 0x38bdf8,
    transparent: true,
    opacity: 0.92,
  });
  const boostFlameLeft = new THREE.Mesh(flameGeo, flameMat);
  boostFlameLeft.position.set(-0.57, 0.28, 2.86);
  boostFlameLeft.visible = false;
  const boostFlameRight = boostFlameLeft.clone();
  boostFlameRight.position.x = 0.57;
  bodyGroup.add(boostFlameLeft, boostFlameRight);

  // 4 Forged Split-Y Alloy Wheels with Brake Rotors, Calipers & Steering Front Pivots
  const wheelRadius = preset.id === 'safari' ? 0.44 : 0.38;
  const wheelWidth = 0.32;
  const wheelSpinGroups: THREE.Group[] = [];

  const attachWheel = (x: number, z: number, isFront: boolean) => {
    const { steerOrMount, spinGroup } = createAlloyWheel(
      wheelRadius,
      wheelWidth,
      x < 0,
      tireMat,
      rimMat,
      barrelMat,
      caliperMat,
      rotorMat,
      accentMat,
    );
    wheelSpinGroups.push(spinGroup);
    steerOrMount.position.set(x, wheelRadius, z);
    root.add(steerOrMount);
    return isFront ? steerOrMount : null;
  };

  const frontLeftSteer = attachWheel(-0.96, -1.36, true)!;
  const frontRightSteer = attachWheel(0.96, -1.36, true)!;
  attachWheel(-0.96, 1.36, false);
  attachWheel(0.96, 1.36, false);

  return {
    root,
    bodyGroup,
    frontLeftSteer,
    frontRightSteer,
    wheelSpinGroups,
    brakeLightsMat,
    boostFlameLeft,
    boostFlameRight,
  };
}

/**
 * Builds an AI Rival Racing Car matching the upgraded sculpted GT3 coupe detail & unique race number.
 */
export function buildRivalVehicle(
  primaryColor: number,
  accentColor: number,
  plateText: string,
  textures: NairobiTexturePack,
): RivalVehicleRig {
  const root = new THREE.Group();
  addContactShadow(root, 3.3, 5.7, textures.contactShadowMap);

  const paintMat = new THREE.MeshPhysicalMaterial({
    color: primaryColor,
    roughness: 0.16,
    metalness: 0.62,
    clearcoat: 1.0,
    clearcoatRoughness: 0.05,
    envMapIntensity: 1.35,
  });
  const accentMat = new THREE.MeshPhysicalMaterial({
    color: accentColor,
    roughness: 0.24,
    metalness: 0.56,
    clearcoat: 0.85,
  });
  const carbonMat = new THREE.MeshPhysicalMaterial({
    map: textures.carbonMap,
    color: 0xffffff,
    roughness: 0.34,
    metalness: 0.28,
    clearcoat: 0.7,
  });
  const glassMat = new THREE.MeshPhysicalMaterial({
    color: 0x08101c,
    roughness: 0.04,
    metalness: 0.92,
    clearcoat: 1.0,
    envMapIntensity: 1.45,
  });
  const trimMat = new THREE.MeshStandardMaterial({ color: 0x13161b, roughness: 0.78, metalness: 0.18 });
  const tireMat = new THREE.MeshStandardMaterial({
    color: 0x141517,
    bumpMap: textures.tireTreadBump,
    bumpScale: 0.025,
    roughness: 0.86,
  });
  const barrelMat = new THREE.MeshStandardMaterial({ color: 0x1e242c, roughness: 0.42, metalness: 0.75 });
  const rimMat = new THREE.MeshStandardMaterial({ color: 0xe5e7eb, roughness: 0.15, metalness: 0.94 });
  const rotorMat = new THREE.MeshStandardMaterial({
    map: textures.brakeRotorMap,
    color: 0xffffff,
    roughness: 0.25,
    metalness: 0.88,
  });
  const caliperMat = new THREE.MeshStandardMaterial({ color: accentColor, roughness: 0.28, metalness: 0.45 });
  const headlightMat = new THREE.MeshStandardMaterial({
    color: 0xffffff,
    emissive: 0xfef9c3,
    emissiveIntensity: 2.0,
    roughness: 0.06,
  });
  const drlMat = new THREE.MeshStandardMaterial({
    color: 0xffffff,
    emissive: 0xe0f2fe,
    emissiveIntensity: 1.8,
  });
  const brakeLightsMat = new THREE.MeshStandardMaterial({
    color: 0x991b1b,
    emissive: 0xef4444,
    emissiveIntensity: 0.85,
    roughness: 0.15,
  });
  const plateMat = new THREE.MeshStandardMaterial({ map: textures.makeLicensePlate(plateText), roughness: 0.36 });
  const raceNumber = deriveRaceNumber(plateText, '07');
  const roundelMat = new THREE.MeshStandardMaterial({
    map: textures.makeNumberRoundel(raceNumber, toHexCss(accentColor)),
    transparent: true,
    roughness: 0.22,
    metalness: 0.25,
    polygonOffset: true,
    polygonOffsetFactor: -1,
    polygonOffsetUnits: -1,
  });

  buildSculptedCoupeParts(
    root,
    paintMat,
    accentMat,
    glassMat,
    carbonMat,
    trimMat,
    rimMat,
    roundelMat,
    false,
  );
  addRacingLightClusters(root, headlightMat, drlMat, brakeLightsMat, trimMat, plateMat, {
    frontZ: -2.32,
    frontY: 0.56,
    rearZ: 2.31,
    rearY: 0.72,
    spanX: 0.66,
    plateY: 0.48,
  });

  const flameGeo = new THREE.ConeGeometry(0.14, 0.85, 8);
  flameGeo.rotateX(Math.PI / 2);
  const flameMat = new THREE.MeshBasicMaterial({ color: 0xf97316, transparent: true, opacity: 0.88 });
  const boostFlameLeft = new THREE.Mesh(flameGeo, flameMat);
  boostFlameLeft.position.set(-0.57, 0.28, 2.8);
  boostFlameLeft.visible = false;
  const boostFlameRight = boostFlameLeft.clone();
  boostFlameRight.position.x = 0.57;
  root.add(boostFlameLeft, boostFlameRight);

  const wheelSpinGroups: THREE.Group[] = [];
  for (const [wx, wz] of [
    [-0.96, -1.36],
    [0.96, -1.36],
    [-0.96, 1.36],
    [0.96, 1.36],
  ]) {
    const { steerOrMount, spinGroup } = createAlloyWheel(
      0.38,
      0.32,
      wx < 0,
      tireMat,
      rimMat,
      barrelMat,
      caliperMat,
      rotorMat,
      accentMat,
    );
    wheelSpinGroups.push(spinGroup);
    steerOrMount.position.set(wx, 0.38, wz);
    root.add(steerOrMount);
  }

  return {
    root,
    wheelSpinGroups,
    brakeLightsMat,
    boostFlameLeft,
    boostFlameRight,
  };
}

/**
 * Builds a glowing translucent Ghost racer sharing the upgraded sculpted GT3 silhouette.
 */
export function buildGhostVehicle(): GhostVehicleRig {
  const root = new THREE.Group();

  const shellMat = new THREE.MeshPhysicalMaterial({
    color: 0x38bdf8,
    emissive: 0x0ea5e9,
    emissiveIntensity: 0.85,
    roughness: 0.14,
    metalness: 0.25,
    transparent: true,
    opacity: 0.36,
    depthWrite: false,
  });

  const accentMat = new THREE.MeshStandardMaterial({
    color: 0xe0f2fe,
    emissive: 0x7dd3fc,
    emissiveIntensity: 1.05,
    roughness: 0.18,
    transparent: true,
    opacity: 0.55,
    depthWrite: false,
  });

  const glassMat = new THREE.MeshStandardMaterial({
    color: 0x0c4a6e,
    emissive: 0x0284c7,
    emissiveIntensity: 0.45,
    roughness: 0.1,
    transparent: true,
    opacity: 0.26,
    depthWrite: false,
  });

  const trimMat = new THREE.MeshStandardMaterial({
    color: 0x0ea5e9,
    emissive: 0x0369a1,
    emissiveIntensity: 0.5,
    transparent: true,
    opacity: 0.32,
    depthWrite: false,
  });

  const wheelMat = new THREE.MeshStandardMaterial({
    color: 0x7dd3fc,
    emissive: 0x0284c7,
    emissiveIntensity: 0.65,
    transparent: true,
    opacity: 0.42,
    depthWrite: false,
  });

  buildSculptedCoupeParts(
    root,
    shellMat,
    accentMat,
    glassMat,
    trimMat,
    trimMat,
    accentMat,
    undefined,
    true,
  );
  root.traverse((obj) => {
    if (obj instanceof THREE.Mesh) {
      obj.castShadow = false;
      obj.receiveShadow = false;
      obj.renderOrder = 2;
    }
  });

  for (const hx of [-0.66, 0.66]) {
    const hl = new THREE.Mesh(new THREE.BoxGeometry(0.42, 0.11, 0.08), accentMat);
    hl.position.set(hx, 0.56, -2.32);
    hl.renderOrder = 2;
    root.add(hl);
  }
  const tailBar = new THREE.Mesh(new THREE.BoxGeometry(1.68, 0.12, 0.08), accentMat);
  tailBar.position.set(0, 0.72, 2.31);
  tailBar.renderOrder = 2;
  root.add(tailBar);

  const haloGeo = new THREE.RingGeometry(2.3, 2.65, 32);
  haloGeo.rotateX(-Math.PI / 2);
  const haloMat = new THREE.MeshBasicMaterial({
    color: 0x38bdf8,
    transparent: true,
    opacity: 0.42,
    side: THREE.DoubleSide,
    depthWrite: false,
  });
  const haloMesh = new THREE.Mesh(haloGeo, haloMat);
  haloMesh.position.y = 0.05;
  haloMesh.renderOrder = 1;
  root.add(haloMesh);

  const wheelSpinGroups: THREE.Group[] = [];
  for (const [wx, wz] of [
    [-0.96, -1.36],
    [0.96, -1.36],
    [-0.96, 1.36],
    [0.96, 1.36],
  ]) {
    const spin = createSimpleWheel(0.38, 0.3, trimMat, wheelMat);
    spin.position.set(wx, 0.38, wz);
    spin.traverse((obj) => {
      if (obj instanceof THREE.Mesh) {
        obj.castShadow = false;
        obj.renderOrder = 2;
      }
    });
    wheelSpinGroups.push(spin);
    root.add(spin);
  }

  return {
    root,
    haloMesh,
    haloMat,
    wheelSpinGroups,
  };
}

/**
 * Builds sculpted composite 3D meshes for authentic Kenyan local traffic archetypes.
 */
export function buildTrafficVehicle(
  archetype: TrafficArchetype,
  liveryIndex: number,
  textures: NairobiTexturePack,
): TrafficVehicleRig {
  const root = new THREE.Group();
  const tireMat = new THREE.MeshStandardMaterial({ color: 0x171717, roughness: 0.88 });
  const rimMat = new THREE.MeshStandardMaterial({ color: 0xb4b8c2, roughness: 0.28, metalness: 0.85 });
  const glassMat = new THREE.MeshPhysicalMaterial({ color: 0x0b1524, roughness: 0.08, metalness: 0.82 });
  const trimMat = new THREE.MeshStandardMaterial({ color: 0x1e2024, roughness: 0.72 });
  const headlightMat = new THREE.MeshStandardMaterial({
    color: 0xffffff,
    emissive: 0xfef3c7,
    emissiveIntensity: 1.4,
  });
  const brakeMat = new THREE.MeshStandardMaterial({
    color: 0x7f1d1d,
    emissive: 0xef4444,
    emissiveIntensity: 0.45,
  });
  const leftBlinkerMat = new THREE.MeshStandardMaterial({
    color: 0x78350f,
    emissive: 0xf59e0b,
    emissiveIntensity: 0.0,
  });
  const rightBlinkerMat = new THREE.MeshStandardMaterial({
    color: 0x78350f,
    emissive: 0xf59e0b,
    emissiveIntensity: 0.0,
  });

  if (archetype === 'bodaboda') {
    addContactShadow(root, 1.2, 2.4, textures.contactShadowMap);
    const frameMat = new THREE.MeshStandardMaterial({
      color: liveryIndex % 2 === 0 ? 0xdc2626 : 0x1d4ed8,
      roughness: 0.32,
      metalness: 0.55,
    });
    const vestMat = new THREE.MeshStandardMaterial({ color: 0xa3e635, roughness: 0.65 });
    const helmetMat = new THREE.MeshStandardMaterial({ color: 0xf8fafc, roughness: 0.22 });

    const body = new THREE.Mesh(new THREE.BoxGeometry(0.42, 0.52, 1.72), frameMat);
    body.position.set(0, 0.68, 0);
    root.add(body);

    const wF = createSimpleWheel(0.32, 0.14, tireMat, rimMat);
    wF.position.set(0, 0.32, -0.68);
    const wR = createSimpleWheel(0.32, 0.14, tireMat, rimMat);
    wR.position.set(0, 0.32, 0.68);
    root.add(wF, wR);

    const riderTorso = new THREE.Mesh(new THREE.BoxGeometry(0.46, 0.62, 0.34), vestMat);
    riderTorso.position.set(0, 1.24, 0.1);
    riderTorso.rotation.x = 0.22;
    root.add(riderTorso);

    const helmet = new THREE.Mesh(new THREE.SphereGeometry(0.19, 12, 10), helmetMat);
    helmet.position.set(0, 1.72, -0.02);
    root.add(helmet);

    const headLamp = new THREE.Mesh(new THREE.SphereGeometry(0.1, 8, 8), headlightMat);
    headLamp.position.set(0, 0.96, -0.84);
    const tail = new THREE.Mesh(new THREE.BoxGeometry(0.18, 0.1, 0.06), brakeMat);
    tail.position.set(0, 0.84, 0.9);
    const lSig = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.06, 0.06), leftBlinkerMat);
    lSig.position.set(-0.22, 0.84, 0.88);
    const rSig = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.06, 0.06), rightBlinkerMat);
    rSig.position.set(0.22, 0.84, 0.88);
    root.add(headLamp, tail, lSig, rSig);

    return {
      root,
      wheelSpinGroups: [wF, wR],
      wheelRadius: 0.32,
      brakeMat,
      leftBlinkerMat,
      rightBlinkerMat,
    };
  }

  if (archetype === 'cityhoppa') {
    addContactShadow(root, 3.1, 9.2, textures.contactShadowMap);
    const busMat = new THREE.MeshPhysicalMaterial({
      color: liveryIndex % 2 === 0 ? 0x0284c7 : 0x0f766e,
      roughness: 0.35,
      metalness: 0.25,
      clearcoat: 0.6,
    });
    const stripeMat = new THREE.MeshStandardMaterial({ color: 0xfacc15, roughness: 0.4 });

    const hull = new THREE.Mesh(new THREE.BoxGeometry(2.35, 2.38, 8.2), busMat);
    hull.position.set(0, 1.6, 0);
    hull.castShadow = true;
    root.add(hull);

    const stripe = new THREE.Mesh(new THREE.BoxGeometry(2.39, 0.28, 8.24), stripeMat);
    stripe.position.set(0, 1.15, 0);
    root.add(stripe);

    const windows = new THREE.Mesh(new THREE.BoxGeometry(2.38, 0.88, 7.65), glassMat);
    windows.position.set(0, 2.1, -0.08);
    root.add(windows);

    const acPod = new THREE.Mesh(new THREE.BoxGeometry(1.5, 0.28, 2.6), trimMat);
    acPod.position.set(0, 2.92, 0.3);
    const frontBumper = new THREE.Mesh(new THREE.BoxGeometry(2.4, 0.32, 0.25), trimMat);
    frontBumper.position.set(0, 0.45, -4.15);
    root.add(acPod, frontBumper);

    const busWheels: THREE.Group[] = [];
    for (const z of [-2.6, 2.4]) {
      const wL = createSimpleWheel(0.48, 0.3, tireMat, rimMat);
      wL.position.set(-1.12, 0.48, z);
      const wR = createSimpleWheel(0.48, 0.3, tireMat, rimMat);
      wR.position.set(1.12, 0.48, z);
      busWheels.push(wL, wR);
      root.add(wL, wR);
    }

    const tail = new THREE.Mesh(new THREE.BoxGeometry(2.0, 0.18, 0.08), brakeMat);
    tail.position.set(0, 0.85, 4.12);
    const lSigF = new THREE.Mesh(new THREE.BoxGeometry(0.2, 0.14, 0.08), leftBlinkerMat);
    lSigF.position.set(-1.05, 0.72, -4.12);
    const rSigF = new THREE.Mesh(new THREE.BoxGeometry(0.2, 0.14, 0.08), rightBlinkerMat);
    rSigF.position.set(1.05, 0.72, -4.12);
    const lSigR = new THREE.Mesh(new THREE.BoxGeometry(0.2, 0.16, 0.08), leftBlinkerMat);
    lSigR.position.set(-1.05, 0.85, 4.12);
    const rSigR = new THREE.Mesh(new THREE.BoxGeometry(0.2, 0.16, 0.08), rightBlinkerMat);
    rSigR.position.set(1.05, 0.85, 4.12);
    root.add(tail, lSigF, rSigF, lSigR, rSigR);

    return {
      root,
      wheelSpinGroups: busWheels,
      wheelRadius: 0.48,
      brakeMat,
      leftBlinkerMat,
      rightBlinkerMat,
    };
  }

  if (archetype === 'matatu') {
    addContactShadow(root, 2.8, 5.8, textures.contactShadowMap);
    const liveryTex = textures.matatuLiveries[liveryIndex % textures.matatuLiveries.length];
    const bodyMat = new THREE.MeshPhysicalMaterial({
      map: liveryTex,
      color: 0xffffff,
      roughness: 0.24,
      metalness: 0.25,
      clearcoat: 0.8,
    });
    const roofMat = new THREE.MeshStandardMaterial({ color: 0xfacc15, roughness: 0.35 });

    const matShape = new THREE.Shape();
    matShape.moveTo(-2.45, 0.3);
    matShape.lineTo(-2.48, 0.95);
    matShape.lineTo(-2.12, 1.92);
    matShape.lineTo(2.38, 1.94);
    matShape.lineTo(2.48, 1.75);
    matShape.lineTo(2.48, 0.32);
    matShape.closePath();

    const matGeo = new THREE.ExtrudeGeometry(matShape, {
      depth: 1.88,
      bevelEnabled: true,
      bevelThickness: 0.06,
      bevelSize: 0.06,
      bevelSegments: 2,
    });
    matGeo.rotateY(-Math.PI / 2);
    matGeo.translate(0.94, 0, 0);
    const body = new THREE.Mesh(matGeo, bodyMat);
    body.castShadow = true;
    root.add(body);

    const windshield = new THREE.Mesh(new THREE.BoxGeometry(1.76, 0.72, 0.1), glassMat);
    windshield.position.set(0, 1.46, -2.35);
    windshield.rotation.x = 0.28;
    root.add(windshield);

    const roof = new THREE.Mesh(new THREE.BoxGeometry(1.82, 0.14, 4.15), roofMat);
    roof.position.set(0, 2.02, 0.12);
    root.add(roof);

    for (const hx of [-0.68, 0.68]) {
      const hl = new THREE.Mesh(new THREE.BoxGeometry(0.32, 0.14, 0.08), headlightMat);
      hl.position.set(hx, 0.68, -2.52);
      root.add(hl);
    }

    const matWheels: THREE.Group[] = [];
    for (const z of [-1.45, 1.45]) {
      const wL = createSimpleWheel(0.38, 0.24, tireMat, rimMat);
      wL.position.set(-0.96, 0.38, z);
      const wR = createSimpleWheel(0.38, 0.24, tireMat, rimMat);
      wR.position.set(0.96, 0.38, z);
      matWheels.push(wL, wR);
      root.add(wL, wR);
    }

    const tail = new THREE.Mesh(new THREE.BoxGeometry(1.72, 0.16, 0.08), brakeMat);
    tail.position.set(0, 0.78, 2.52);
    const lSigF = new THREE.Mesh(new THREE.BoxGeometry(0.16, 0.12, 0.08), leftBlinkerMat);
    lSigF.position.set(-0.88, 0.68, -2.52);
    const rSigF = new THREE.Mesh(new THREE.BoxGeometry(0.16, 0.12, 0.08), rightBlinkerMat);
    rSigF.position.set(0.88, 0.68, -2.52);
    const lSigR = new THREE.Mesh(new THREE.BoxGeometry(0.16, 0.14, 0.08), leftBlinkerMat);
    lSigR.position.set(-0.88, 0.78, 2.52);
    const rSigR = new THREE.Mesh(new THREE.BoxGeometry(0.16, 0.14, 0.08), rightBlinkerMat);
    rSigR.position.set(0.88, 0.78, 2.52);
    root.add(tail, lSigF, rSigF, lSigR, rSigR);

    return {
      root,
      wheelSpinGroups: matWheels,
      wheelRadius: 0.38,
      brakeMat,
      leftBlinkerMat,
      rightBlinkerMat,
    };
  }

  // Sculpted Saloon Taxi or Safari Land Cruiser
  addContactShadow(root, 2.7, 5.0, textures.contactShadowMap);
  const isSafari = archetype === 'safari';
  const carColors = [0xf8fafc, 0x64748b, 0x334155, 0x0f172a];
  const color = isSafari ? 0xd6c7a9 : carColors[liveryIndex % carColors.length];
  const bodyMat = new THREE.MeshPhysicalMaterial({
    color,
    roughness: isSafari ? 0.38 : 0.2,
    metalness: 0.42,
    clearcoat: isSafari ? 0.35 : 0.9,
  });

  const shape = new THREE.Shape();
  if (isSafari) {
    shape.moveTo(-2.15, 0.32);
    shape.lineTo(-2.18, 0.84);
    shape.lineTo(-1.3, 1.0);
    shape.lineTo(-0.75, 1.68);
    shape.lineTo(1.8, 1.68);
    shape.lineTo(2.14, 0.96);
    shape.lineTo(2.16, 0.34);
    shape.closePath();
  } else {
    shape.moveTo(-2.12, 0.24);
    shape.lineTo(-2.16, 0.58);
    shape.lineTo(-1.25, 0.8);
    shape.lineTo(-0.6, 1.32);
    shape.lineTo(0.85, 1.32);
    shape.lineTo(1.6, 0.88);
    shape.lineTo(2.12, 0.82);
    shape.lineTo(2.14, 0.26);
    shape.closePath();
  }

  const carGeo = new THREE.ExtrudeGeometry(shape, {
    depth: 1.72,
    bevelEnabled: true,
    bevelThickness: 0.07,
    bevelSize: 0.07,
    bevelSegments: 2,
  });
  carGeo.rotateY(-Math.PI / 2);
  carGeo.translate(0.86, 0, 0);
  const hull = new THREE.Mesh(carGeo, bodyMat);
  hull.castShadow = true;
  root.add(hull);

  const glass = new THREE.Mesh(
    new THREE.BoxGeometry(1.56, isSafari ? 0.5 : 0.44, isSafari ? 2.35 : 1.75),
    glassMat,
  );
  glass.position.set(0, isSafari ? 1.36 : 1.08, 0.22);
  root.add(glass);

  if (isSafari) {
    const rack = new THREE.Mesh(new THREE.BoxGeometry(1.54, 0.1, 2.0), trimMat);
    rack.position.set(0, 1.78, 0.38);
    root.add(rack);
  } else if (liveryIndex % 2 === 0) {
    const taxiBand = new THREE.Mesh(
      new THREE.BoxGeometry(1.88, 0.14, 4.18),
      new THREE.MeshStandardMaterial({ color: 0xfacc15, roughness: 0.4 }),
    );
    taxiBand.position.set(0, 0.56, 0);
    root.add(taxiBand);
  }

  for (const hx of [-0.62, 0.62]) {
    const hl = new THREE.Mesh(new THREE.BoxGeometry(0.32, 0.12, 0.08), headlightMat);
    hl.position.set(hx, 0.62, -2.2);
    root.add(hl);
  }

  const carWheels: THREE.Group[] = [];
  const wr = isSafari ? 0.42 : 0.34;
  for (const z of [-1.28, 1.28]) {
    const wL = createSimpleWheel(wr, 0.24, tireMat, rimMat);
    wL.position.set(-0.92, wr, z);
    const wR = createSimpleWheel(wr, 0.24, tireMat, rimMat);
    wR.position.set(0.92, wr, z);
    carWheels.push(wL, wR);
    root.add(wL, wR);
  }

  const tail = new THREE.Mesh(new THREE.BoxGeometry(1.6, 0.14, 0.08), brakeMat);
  tail.position.set(0, 0.68, 2.18);
  const lSigF = new THREE.Mesh(new THREE.BoxGeometry(0.15, 0.1, 0.08), leftBlinkerMat);
  lSigF.position.set(-0.82, 0.62, -2.2);
  const rSigF = new THREE.Mesh(new THREE.BoxGeometry(0.15, 0.1, 0.08), rightBlinkerMat);
  rSigF.position.set(0.82, 0.62, -2.2);
  const lSigR = new THREE.Mesh(new THREE.BoxGeometry(0.15, 0.12, 0.08), leftBlinkerMat);
  lSigR.position.set(-0.82, 0.68, 2.18);
  const rSigR = new THREE.Mesh(new THREE.BoxGeometry(0.15, 0.12, 0.08), rightBlinkerMat);
  rSigR.position.set(0.82, 0.68, 2.18);
  root.add(tail, lSigF, rSigF, lSigR, rSigR);

  return {
    root,
    wheelSpinGroups: carWheels,
    wheelRadius: wr,
    brakeMat,
    leftBlinkerMat,
    rightBlinkerMat,
  };
}
