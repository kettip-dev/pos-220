import React, { useEffect, useMemo, useRef } from "react";
import { IconPhotoPlus, IconTrash, IconX } from "@tabler/icons-react";
import clsx from "clsx";
import { useTranslation } from "react-i18next";
import { getImageURL } from "../../helpers/ImageHelper";

// Quick picks for category tiles; any emoji can also be typed in.
export const CATEGORY_EMOJI_PRESETS = [
  "❤️", "⭐", "🔥", "🍣", "🍱", "🥩", "🐟", "🍢",
  "🍜", "🍤", "🍲", "🍛", "🍚", "🍝", "🥟", "🍕",
  "🍔", "🌮", "🥗", "🍗", "🍖", "🦐", "🦀", "🍟",
  "🥖", "🍰", "🍨", "🍮", "🍩", "☕", "🍵", "🧋",
  "🥤", "🍺", "🍶", "🍷", "🍸", "🌶️", "🌱", "🎁",
];

/**
 * Category tile visual: uploaded image > emoji > initials.
 * `previewUrl` (object URL of an unsaved file) wins over everything.
 */
export function CategoryIconTile({ icon, image, title, previewUrl, className, emojiClassName = "text-2xl", fallbackClassName = "text-lg" }) {
  const src = previewUrl || (image ? getImageURL(image) : null);
  return (
    <span className={clsx("overflow-hidden flex items-center justify-center shrink-0", className)}>
      {src ? (
        <img src={src} alt="" loading="lazy" className="w-full h-full object-cover" />
      ) : icon ? (
        <span className={clsx("leading-none select-none", emojiClassName)} aria-hidden="true">{icon}</span>
      ) : (
        <span className={clsx("font-black uppercase select-none", fallbackClassName)}>
          {String(title || "?").trim().slice(0, 2)}
        </span>
      )}
    </span>
  );
}

/**
 * Picker for a category's emoji and photo.
 * value: { icon, image, file, removeImage }  — image is the stored path, file an unsaved upload.
 */
export function CategoryIconPicker({ value, onChange, title }) {
  const { t } = useTranslation();
  const fileRef = useRef(null);
  const { icon = "", image = null, file = null, removeImage = false } = value || {};

  const previewUrl = useMemo(() => (file ? URL.createObjectURL(file) : null), [file]);
  useEffect(() => () => previewUrl && URL.revokeObjectURL(previewUrl), [previewUrl]);

  const shownImage = removeImage ? null : image;
  const hasPhoto = Boolean(previewUrl || shownImage);

  return (
    <div>
      <label className="mb-1 block text-gray-500 text-sm font-medium">
        {t("categories.icon", "Icon")}
      </label>
      <div className="flex items-start gap-3">
        <CategoryIconTile
          icon={icon}
          image={shownImage}
          previewUrl={previewUrl}
          title={title}
          className="w-16 h-16 rounded-2xl bg-restro-gray border border-restro-border-green text-restro-text/50"
          emojiClassName="text-3xl"
        />
        <div className="flex-1 min-w-0 flex flex-wrap gap-2">
          <input
            ref={fileRef}
            type="file"
            accept="image/*"
            className="hidden"
            onChange={(e) => {
              const picked = e.target.files?.[0];
              e.target.value = "";
              if (picked) onChange({ ...value, file: picked, removeImage: false });
            }}
          />
          <button
            type="button"
            onClick={() => fileRef.current?.click()}
            className="min-h-[42px] px-3 rounded-xl border border-restro-border-green bg-restro-gray hover:bg-restro-button-hover text-sm font-medium text-restro-text flex items-center gap-1.5 transition active:scale-95"
          >
            <IconPhotoPlus size={18} />
            {hasPhoto ? t("categories.change_photo", "Change photo") : t("categories.upload_photo", "Upload photo")}
          </button>
          {hasPhoto && (
            <button
              type="button"
              onClick={() => onChange({ ...value, file: null, removeImage: Boolean(image) })}
              className="min-h-[42px] px-3 rounded-xl text-sm font-medium text-restro-red hover:bg-red-50 dark:hover:bg-red-900/20 flex items-center gap-1.5 transition active:scale-95"
            >
              <IconTrash size={18} />
              {t("categories.remove_photo", "Remove photo")}
            </button>
          )}
          <p className="w-full text-[11px] text-gray-400">
            {t("categories.icon_hint", "A photo is shown instead of the emoji when both are set.")}
          </p>
        </div>
      </div>

      <div className="mt-3 grid grid-cols-8 gap-1">
        {CATEGORY_EMOJI_PRESETS.map((emoji) => (
          <button
            key={emoji}
            type="button"
            onClick={() => onChange({ ...value, icon: icon === emoji ? "" : emoji })}
            aria-pressed={icon === emoji}
            className={clsx(
              "h-[42px] rounded-xl text-xl flex items-center justify-center transition active:scale-95",
              icon === emoji
                ? "bg-restro-green/15 ring-2 ring-restro-green"
                : "hover:bg-restro-button-hover"
            )}
          >
            {emoji}
          </button>
        ))}
      </div>

      <div className="mt-2 relative flex items-center">
        <input
          type="text"
          value={icon}
          maxLength={16}
          onChange={(e) => onChange({ ...value, icon: e.target.value })}
          placeholder={t("categories.custom_emoji", "Or type / paste any emoji")}
          className="text-sm w-full rounded-xl pl-4 pr-11 py-2.5 border border-restro-border-green dark:bg-black bg-restro-gray focus:outline-restro-border-green min-h-[42px]"
        />
        {icon && (
          <button
            type="button"
            onClick={() => onChange({ ...value, icon: "" })}
            className="absolute right-0 w-[42px] h-[42px] flex items-center justify-center text-gray-400 hover:text-restro-text"
            aria-label={t("categories.clear_icon", "Clear icon")}
          >
            <IconX size={16} />
          </button>
        )}
      </div>
    </div>
  );
}
