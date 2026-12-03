// 拼音字段的唯一口径：显示用带调拼音（NFC），搜索串由它派生，绝不单独维护。
//
// 背景：extract-dict.mjs 早期把 NFD 拆出来的组合声调符号用 [^a-z ]+ 替换成了
// 空格，`biāo` 被写成 `bia o`；手机端按空格切读音，`biao` 就搜不到。
// 这里先把组合符号删掉，再清洗其它字符——顺序反了就会把声调变成空格。

/** 去声调：NFD 只用于临时拆符号，绝不写回数据。ü→u、v 由调用方另行归一。 */
export function stripTone(value) {
  return String(value ?? "")
    .normalize("NFD")
    .replace(/\p{Mn}/gu, "")
    .toLowerCase()
    .replace(/[^a-z ]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

/** 一个读音去掉声调后只应剩下小写字母；空串表示这个字没有拼音。 */
export function isReadingBase(value) {
  return /^[a-z]+$/.test(value);
}

/**
 * 校验 `pinyin`（显示）与 `pinyinSearch`（搜索）这一对。
 *
 * 关键不变量：search 必须等于 stripTone(display)。只校验字符集不够——
 * `qian` 被拆成 `qi an` 时，两个片段都是合法字母，只有和源串比对才能发现。
 */
export function pinyinPairError(pinyin, search, char = "") {
  const name = char ? `「${char}」` : "";
  if (typeof pinyin !== "string" || typeof search !== "string") {
    return `${name}拼音字段不是字符串`;
  }
  if (pinyin.length === 0) {
    return search.length === 0 ? "" : `${name}无声调拼音但有搜索串：${search}`;
  }
  if (pinyin !== pinyin.normalize("NFC")) {
    return `${name}拼音不是 NFC：${JSON.stringify(pinyin)}`;
  }
  // 只允许字母、组合符号和分隔空格；汉字/数字/标点都不该出现在拼音里。
  if (!/^[\p{L}\p{M} ]+$/u.test(pinyin)) {
    return `${name}拼音含非法字符：${JSON.stringify(pinyin)}`;
  }
  if (!/^[a-z ]*$/.test(search)) {
    return `${name}搜索串含非法字符：${JSON.stringify(search)}`;
  }
  const expected = stripTone(pinyin);
  if (expected !== search) {
    return `${name}搜索串与拼音不一致：${JSON.stringify(pinyin)} → ${JSON.stringify(search)}，应为 ${JSON.stringify(expected)}`;
  }
  const readings = pinyin.split(" ");
  if (readings.length !== search.split(" ").length) {
    return `${name}读音数与搜索串不一致：${JSON.stringify(pinyin)} / ${JSON.stringify(search)}`;
  }
  for (const reading of readings) {
    const base = stripTone(reading);
    if (!isReadingBase(base)) {
      return `${name}读音不是纯字母：${JSON.stringify(reading)}`;
    }
  }
  return "";
}

export function assertPinyinPair(pinyin, search, char = "") {
  const error = pinyinPairError(pinyin, search, char);
  if (error) {
    throw new Error(error);
  }
}

/** 逐条校验一张同构字表（dict / dict-ext-a / dict-ext-b / meta）。 */
export function assertPinyinTable(label, table) {
  const chars = table.chars ?? [];
  const pinyin = table.pinyin ?? [];
  const search = table.pinyinSearch ?? [];
  if (pinyin.length !== chars.length || search.length !== chars.length) {
    throw new Error(`${label} 拼音数组长度与 chars 不一致`);
  }
  for (let i = 0; i < chars.length; i++) {
    assertPinyinPair(pinyin[i], search[i], chars[i]);
  }
}
