/**
 * Promotion banners on the home page of the customer app. A store keeps them,
 * in order, in `store_online_ordering_settings.banners_json`.
 */
const fs = require("fs");
const path = require("path");
const { nanoid } = require("nanoid");
const {
  validateImageFile,
  getActiveStorageConfig,
  getStorageProvider,
  buildObjectKey,
  detectStorageType,
} = require("../utils/imageStorage");

const MAX_BANNERS = 8;
const LINK_TYPES = ["none", "menu", "category", "item"];
const DAY = /^\d{4}-\d{2}-\d{2}$/;

const badRequest = (message) => {
  const err = new Error(message);
  err.statusCode = 400;
  return err;
};

/** Only pictures uploaded as banners by this store, so nothing else can be shown or deleted. */
const isOwnImage = (tenantId, image) =>
  [`/public/${tenantId}/`, buildObjectKey(tenantId, "store", "")].some(
    (folder) => image.startsWith(folder) && /^banner-[A-Za-z0-9_-]{1,64}$/.test(image.slice(folder.length))
  );

exports.normalizeBanners = (tenantId, raw) => {
  if (!Array.isArray(raw)) return [];
  if (raw.length > MAX_BANNERS) throw badRequest(`You can add up to ${MAX_BANNERS} banners.`);
  return raw.map((b) => {
    const image = String(b?.image || "");
    if (!isOwnImage(tenantId, image)) throw badRequest("Please upload a picture for every banner.");
    const linkId = Number(b.link_id);
    const linkType = LINK_TYPES.includes(b.link_type) ? b.link_type : "none";
    const needsId = linkType === "category" || linkType === "item";
    const startsOn = DAY.test(b.starts_on) ? b.starts_on : null;
    const endsOn = DAY.test(b.ends_on) ? b.ends_on : null;
    if (startsOn && endsOn && endsOn < startsOn) throw badRequest("A banner ends before it starts.");
    return {
      image,
      title: String(b.title || "").trim().slice(0, 80),
      link_type: needsId && !(linkId > 0) ? "none" : linkType,
      link_id: needsId && linkId > 0 ? linkId : null,
      starts_on: startsOn,
      ends_on: endsOn,
    };
  });
};

/** Banners to show on a day ("YYYY-MM-DD", Cambodia). A link to a dish or category that is gone is dropped. */
exports.bannersForApp = (banners, { today, itemIds, categoryIds }) =>
  banners
    .filter((b) => (!b.starts_on || b.starts_on <= today) && (!b.ends_on || b.ends_on >= today))
    .map(({ image, title, link_type, link_id }) => {
      const known = { item: itemIds, category: categoryIds }[link_type];
      return known && !known.has(link_id)
        ? { image, title, link_type: "none", link_id: null }
        : { image, title, link_type, link_id };
    });

const localPath = (tenantId, id) => path.resolve(__dirname, "../../public", String(tenantId), id);

exports.uploadBannerImage = async (tenantId, file) => {
  const validation = validateImageFile(file);
  if (!validation.valid) throw badRequest(validation.error);
  const id = `banner-${nanoid()}`;
  const storage = await getActiveStorageConfig();
  const provider = getStorageProvider(storage);
  if (storage.mode === "cloud") {
    const key = buildObjectKey(tenantId, "store", id);
    await provider.upload(key, file, file.mimetype);
    return key;
  }
  await provider.upload(localPath(tenantId, id), file, file.mimetype);
  return `/public/${tenantId}/${id}`;
};

/** Delete the pictures of banners that were removed. A failure only leaves a file behind. */
exports.deleteUnusedBannerImages = async (tenantId, before, after) => {
  const kept = new Set(after.map((b) => b.image));
  const unused = before.map((b) => b.image).filter((image) => !kept.has(image) && isOwnImage(tenantId, image));
  if (!unused.length) return;
  try {
    const storage = await getActiveStorageConfig();
    for (const image of unused) {
      if (detectStorageType(image) === "local") {
        await fs.promises.rm(localPath(tenantId, path.basename(image)), { force: true });
      } else if (storage.mode === "cloud") {
        await getStorageProvider(storage).delete(image);
      }
    }
  } catch (error) {
    console.error("[mobile_banners] Could not delete old banner pictures:", error.message);
  }
};
