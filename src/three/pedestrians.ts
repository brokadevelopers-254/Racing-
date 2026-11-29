import * as THREE from 'three';
import type { PedestrianAgent } from '../game/pedestrians';
import type { NairobiTexturePack } from './textures';

export interface PedestrianRig {
  root: THREE.Group;
  bodyBobGroup: THREE.Group;
  leftLeg: THREE.Group;
  rightLeg: THREE.Group;
  leftArm: THREE.Group;
  rightArm: THREE.Group;
}

export interface PedestrianRigFactory {
  buildRig: (agent: PedestrianAgent) => PedestrianRig;
  dispose: () => void;
}

/**
 * Shared geometry & cached material factory for articulated sidewalk pedestrians.
 * Local forward = -Z so `root.rotation.y = -agent.heading` aligns with Nairobi world coords.
 * Grounded with soles at y = 0 and contact shadow disc at y = 0.02.
 */
export function createPedestrianRigFactory(
  textures: NairobiTexturePack,
  isSoftwareGl: boolean,
): PedestrianRigFactory {
  const geometries: THREE.BufferGeometry[] = [];
  const trackGeo = <T extends THREE.BufferGeometry>(g: T): T => {
    geometries.push(g);
    return g;
  };

  // Shared geometries
  const shadowGeo = trackGeo(new THREE.PlaneGeometry(0.85, 0.85));
  shadowGeo.rotateX(-Math.PI / 2);

  // Leg pivot sits at hip height y = 0.72; limb + shoe extend down to y = -0.72 (ground = 0)
  const legGeo = trackGeo(new THREE.BoxGeometry(0.16, 0.62, 0.17));
  legGeo.translate(0, -0.31, 0);

  const shoeGeo = trackGeo(new THREE.BoxGeometry(0.17, 0.1, 0.24));
  shoeGeo.translate(0, -0.67, -0.03); // Toe points forward (-Z)

  // Torso (waist y = 0.72 -> shoulder y = 1.32)
  const torsoGeo = trackGeo(new THREE.BoxGeometry(0.42, 0.6, 0.24));
  const collarGeo = trackGeo(new THREE.BoxGeometry(0.24, 0.06, 0.2));
  const beltGeo = trackGeo(new THREE.BoxGeometry(0.43, 0.07, 0.25));

  // Arm pivot at shoulder height y = 1.26
  const sleeveGeo = trackGeo(new THREE.BoxGeometry(0.13, 0.44, 0.14));
  sleeveGeo.translate(0, -0.22, 0);
  const handGeo = trackGeo(new THREE.BoxGeometry(0.11, 0.12, 0.12));
  handGeo.translate(0, -0.49, 0);

  // Head + Hair cap
  const headGeo = trackGeo(new THREE.BoxGeometry(0.24, 0.25, 0.24));
  const hairGeo = trackGeo(new THREE.BoxGeometry(0.26, 0.09, 0.26));

  // Accessories
  const briefcaseGeo = trackGeo(new THREE.BoxGeometry(0.08, 0.26, 0.34));
  briefcaseGeo.translate(0.04, -0.6, 0);
  const backpackGeo = trackGeo(new THREE.BoxGeometry(0.32, 0.38, 0.14));

  // Shared & cached materials
  const materials: THREE.Material[] = [];
  const trackMat = <T extends THREE.Material>(m: T): T => {
    materials.push(m);
    return m;
  };

  const shadowMat = trackMat(
    new THREE.MeshBasicMaterial({
      map: textures.contactShadowMap,
      transparent: true,
      opacity: 0.48,
      depthWrite: false,
    }),
  );
  const shoeMat = trackMat(
    new THREE.MeshStandardMaterial({ color: 0x18181b, roughness: 0.85, metalness: 0.05 }),
  );
  const hairMat = trackMat(
    new THREE.MeshStandardMaterial({ color: 0x1c1917, roughness: 0.92, metalness: 0.02 }),
  );
  const briefcaseMat = trackMat(
    new THREE.MeshStandardMaterial({ color: 0x78350f, roughness: 0.65, metalness: 0.15 }),
  );
  const backpackMat = trackMat(
    new THREE.MeshStandardMaterial({ color: 0x0f766e, roughness: 0.82, metalness: 0.05 }),
  );

  const colorMatCache = new Map<string, THREE.MeshStandardMaterial>();
  const getColorMat = (color: number, roughness: number): THREE.MeshStandardMaterial => {
    const key = `${color}-${roughness}`;
    let mat = colorMatCache.get(key);
    if (!mat) {
      mat = trackMat(
        new THREE.MeshStandardMaterial({
          color,
          roughness,
          metalness: 0.05,
        }),
      );
      colorMatCache.set(key, mat);
    }
    return mat;
  };

  const buildRig = (agent: PedestrianAgent): PedestrianRig => {
    const root = new THREE.Group();
    const bodyBobGroup = new THREE.Group();
    root.add(bodyBobGroup);

    const shadow = new THREE.Mesh(shadowGeo, shadowMat);
    shadow.position.y = 0.02;
    root.add(shadow);

    const shirtMat = getColorMat(agent.shirtColor, 0.78);
    const pantsMat = getColorMat(agent.pantsColor, 0.86);
    const skinMat = getColorMat(agent.skinTone, 0.72);

    const enableShadow = !isSoftwareGl;

    // Legs pivoted at hip y = 0.72
    const leftLeg = new THREE.Group();
    leftLeg.position.set(-0.11, 0.72, 0);
    const leftLegMesh = new THREE.Mesh(legGeo, pantsMat);
    leftLegMesh.castShadow = enableShadow;
    leftLeg.add(leftLegMesh);
    leftLeg.add(new THREE.Mesh(shoeGeo, shoeMat));
    bodyBobGroup.add(leftLeg);

    const rightLeg = new THREE.Group();
    rightLeg.position.set(0.11, 0.72, 0);
    const rightLegMesh = new THREE.Mesh(legGeo, pantsMat);
    rightLegMesh.castShadow = enableShadow;
    rightLeg.add(rightLegMesh);
    rightLeg.add(new THREE.Mesh(shoeGeo, shoeMat));
    bodyBobGroup.add(rightLeg);

    // Torso & waist trim
    const torso = new THREE.Mesh(torsoGeo, shirtMat);
    torso.position.set(0, 1.02, 0);
    torso.castShadow = enableShadow;
    bodyBobGroup.add(torso);

    const belt = new THREE.Mesh(beltGeo, shoeMat);
    belt.position.set(0, 0.74, 0);
    bodyBobGroup.add(belt);

    const collar = new THREE.Mesh(collarGeo, skinMat);
    collar.position.set(0, 1.33, 0);
    bodyBobGroup.add(collar);

    // Head & Hair
    const head = new THREE.Mesh(headGeo, skinMat);
    head.position.set(0, 1.48, 0);
    head.castShadow = enableShadow;
    bodyBobGroup.add(head);

    const hair = new THREE.Mesh(hairGeo, hairMat);
    hair.position.set(0, 1.61, 0.01);
    bodyBobGroup.add(hair);

    // Arms pivoted at shoulder y = 1.26
    const leftArm = new THREE.Group();
    leftArm.position.set(-0.29, 1.26, 0);
    const leftSleeve = new THREE.Mesh(sleeveGeo, shirtMat);
    leftSleeve.castShadow = enableShadow;
    leftArm.add(leftSleeve);
    leftArm.add(new THREE.Mesh(handGeo, skinMat));
    bodyBobGroup.add(leftArm);

    const rightArm = new THREE.Group();
    rightArm.position.set(0.29, 1.26, 0);
    const rightSleeve = new THREE.Mesh(sleeveGeo, shirtMat);
    rightSleeve.castShadow = enableShadow;
    rightArm.add(rightSleeve);
    rightArm.add(new THREE.Mesh(handGeo, skinMat));
    if (agent.accessory === 'briefcase') {
      const briefcase = new THREE.Mesh(briefcaseGeo, briefcaseMat);
      briefcase.castShadow = enableShadow;
      rightArm.add(briefcase);
    }
    bodyBobGroup.add(rightArm);

    if (agent.accessory === 'backpack') {
      const backpack = new THREE.Mesh(backpackGeo, backpackMat);
      backpack.position.set(0, 1.04, 0.18); // Behind torso (+Z)
      backpack.castShadow = enableShadow;
      bodyBobGroup.add(backpack);
    }

    root.position.set(agent.x, 0, agent.z);
    root.rotation.y = -agent.heading;

    return {
      root,
      bodyBobGroup,
      leftLeg,
      rightLeg,
      leftArm,
      rightArm,
    };
  };

  const dispose = () => {
    for (const g of geometries) g.dispose();
    for (const m of materials) m.dispose();
    colorMatCache.clear();
  };

  return { buildRig, dispose };
}
