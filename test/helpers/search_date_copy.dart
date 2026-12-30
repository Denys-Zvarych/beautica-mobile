// Phase 762 — the Ukrainian wording of «Коли?» as the phase doc fixes it (D1,
// D7, D9), in ONE place for the widget, golden and E2E tests. Deliberately NOT
// read from AppLocalizations: that would make a wording change invisible.

const String kWhenTitle = 'Коли?';
const String kWhenHint = 'Оберіть день або період';
const String kWhenApply = 'Застосувати';
const String kWhenReset = 'Скинути';
const String kWhenEmptyTitle = 'Нічого не знайдено';
const String kWhenEmptyDay =
    'На цей день нікого не знайшли. Спробуйте інший день або змініть запит';
const String kWhenEmptyPeriod =
    'На ці дні нікого не знайшли. Спробуйте інші дні або змініть запит';
const String kWhenRemoveDate = 'Прибрати дату';
const String kWhenDayPassed = 'Обраний день уже минув';
