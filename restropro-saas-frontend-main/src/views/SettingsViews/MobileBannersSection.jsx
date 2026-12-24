import React, { useRef, useState } from "react";
import { toast } from "react-hot-toast";
import { IconArrowDown, IconArrowUp, IconPhoto, IconPlus, IconTrash } from "@tabler/icons-react";
import { iconStroke } from "../../config/config";
import { getImageURL } from "../../helpers/ImageHelper";
import { uploadMobileBanner } from "../../controllers/online_orders.controller";
import { useCategories } from "../../controllers/settings.controller";
import { useMenuItems } from "../../controllers/menu_item.controller";

const MAX_BANNERS = 8;
const inputClass =
  "w-full h-[44px] px-3 rounded-xl bg-white dark:bg-[#252525] text-sm text-slate-900 dark:text-white focus:outline-none focus:ring-2 focus:ring-[#59A352]";
const labelClass = "block text-xs font-bold text-slate-600 dark:text-gray-300 mb-1";
const iconButtonClass =
  "w-[42px] h-[42px] rounded-xl flex items-center justify-center text-slate-600 dark:text-gray-300 hover:bg-white dark:hover:bg-[#333] disabled:opacity-30";

/** Pictures that slide on the home page of the customer app. */
export default function MobileBannersSection({ banners, onChange }) {
  const fileInput = useRef(null);
  const [uploading, setUploading] = useState(false);
  const { data: categories } = useCategories();
  const { data: menuItems } = useMenuItems();

  const update = (index, changes) =>
    onChange((list) => list.map((b, i) => (i === index ? { ...b, ...changes } : b)));

  const move = (index, step) =>
    onChange((list) => {
      const next = [...list];
      [next[index], next[index + step]] = [next[index + step], next[index]];
      return next;
    });

  const addPicture = async (e) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file) return;
    if (file.size > 2 * 1024 * 1024) {
      toast.error("The picture must be smaller than 2 MB.");
      return;
    }
    setUploading(true);
    try {
      const { data } = await uploadMobileBanner(file);
      onChange((list) => [
        ...list,
        { image: data.image, title: "", link_type: "menu", link_id: null, starts_on: null, ends_on: null },
      ]);
    } catch (err) {
      toast.error(err?.response?.data?.message || "Could not upload the picture.");
    } finally {
      setUploading(false);
    }
  };

  return (
    <section className="rounded-3xl border border-gray-200/80 dark:border-gray-800 bg-white dark:bg-[#252525] p-5 space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-base font-extrabold text-slate-900 dark:text-white flex items-center gap-2">
            <IconPhoto size={20} stroke={iconStroke} className="text-[#59A352]" />
            Promotion Banners
          </h2>
          <p className="text-xs text-slate-500 dark:text-gray-400 mt-1">
            They slide at the top of the customer app. Use wide pictures, 1200 × 600, up to 2 MB. Up to {MAX_BANNERS}{" "}
            banners.
          </p>
        </div>
        <button
          type="button"
          disabled={uploading || banners.length >= MAX_BANNERS}
          onClick={() => fileInput.current?.click()}
          className="h-[44px] px-4 rounded-2xl bg-[#59A352] hover:bg-[#4a8b44] text-white text-sm font-bold flex items-center gap-2 active:scale-95 disabled:opacity-50"
        >
          <IconPlus size={18} stroke={iconStroke} />
          {uploading ? "Uploading..." : "Add banner"}
        </button>
        <input
          ref={fileInput}
          type="file"
          accept="image/jpeg,image/png,image/webp,image/gif"
          onChange={addPicture}
          className="hidden"
        />
      </div>

      {banners.map((b, i) => (
        <div key={b.image} className="rounded-2xl bg-gray-50 dark:bg-[#1e1e1e] p-3 flex flex-col sm:flex-row gap-4">
          <img
            src={getImageURL(b.image)}
            alt={b.title || `Banner ${i + 1}`}
            className="w-full sm:w-56 aspect-[2/1] object-cover rounded-xl shrink-0 self-start"
          />
          <div className="flex-1 min-w-0 space-y-3">
            <div>
              <label className={labelClass} htmlFor={`banner-title-${i}`}>
                Name (shown on the promotions page)
              </label>
              <input
                id={`banner-title-${i}`}
                type="text"
                maxLength={80}
                value={b.title}
                onChange={(e) => update(i, { title: e.target.value })}
                className={inputClass}
              />
            </div>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className={labelClass} htmlFor={`banner-link-${i}`}>
                  When tapped, open
                </label>
                <select
                  id={`banner-link-${i}`}
                  value={b.link_type}
                  onChange={(e) => update(i, { link_type: e.target.value, link_id: null })}
                  className={inputClass}
                >
                  <option value="menu">The menu</option>
                  <option value="category">A category</option>
                  <option value="item">A dish</option>
                  <option value="none">Nothing</option>
                </select>
              </div>
              {(b.link_type === "category" || b.link_type === "item") && (
                <div>
                  <label className={labelClass} htmlFor={`banner-target-${i}`}>
                    {b.link_type === "category" ? "Category" : "Dish"}
                  </label>
                  <select
                    id={`banner-target-${i}`}
                    required
                    value={b.link_id ?? ""}
                    onChange={(e) => update(i, { link_id: Number(e.target.value) || null })}
                    className={inputClass}
                  >
                    <option value="">Choose</option>
                    {((b.link_type === "category" ? categories : menuItems) || []).map((target) => (
                      <option key={target.id} value={target.id}>
                        {target.title}
                      </option>
                    ))}
                  </select>
                </div>
              )}
              <div>
                <label className={labelClass} htmlFor={`banner-start-${i}`}>
                  First day (optional)
                </label>
                <input
                  id={`banner-start-${i}`}
                  type="date"
                  value={b.starts_on || ""}
                  onChange={(e) => update(i, { starts_on: e.target.value || null })}
                  className={inputClass}
                />
              </div>
              <div>
                <label className={labelClass} htmlFor={`banner-end-${i}`}>
                  Last day (optional)
                </label>
                <input
                  id={`banner-end-${i}`}
                  type="date"
                  min={b.starts_on || undefined}
                  value={b.ends_on || ""}
                  onChange={(e) => update(i, { ends_on: e.target.value || null })}
                  className={inputClass}
                />
              </div>
            </div>
          </div>
          <div className="flex sm:flex-col gap-1">
            <button type="button" aria-label="Move up" disabled={i === 0} onClick={() => move(i, -1)} className={iconButtonClass}>
              <IconArrowUp size={20} stroke={iconStroke} />
            </button>
            <button
              type="button"
              aria-label="Move down"
              disabled={i === banners.length - 1}
              onClick={() => move(i, 1)}
              className={iconButtonClass}
            >
              <IconArrowDown size={20} stroke={iconStroke} />
            </button>
            <button
              type="button"
              aria-label="Remove banner"
              onClick={() => onChange((list) => list.filter((_, n) => n !== i))}
              className={`${iconButtonClass} text-red-600 dark:text-red-400`}
            >
              <IconTrash size={20} stroke={iconStroke} />
            </button>
          </div>
        </div>
      ))}
      <p className="text-xs text-slate-500 dark:text-gray-400">
        {banners.length
          ? "Press Save below to show your changes in the app."
          : "With no banners, the app shows its own slides about pickup and delivery."}
      </p>
    </section>
  );
}
