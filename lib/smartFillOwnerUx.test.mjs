import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const source = fs.readFileSync(new URL('../app/panel/page.js', import.meta.url), 'utf8');

test('Smart Fill owner cards separate unmet demand and cancelled slots', () => {
  assert.match(source, /ביקוש לקוח שלא מולא/);
  assert.match(source, /שליחת הצעה/);
  assert.match(source, /בחירת זמן אחר/);
  assert.match(source, /השאר ברשימת המתנה/);
  assert.match(source, /מקום שהתפנה/);
  assert.match(source, /מילוי אוטומטי/);
  assert.match(source, /מילוי ידני/);
  assert.match(source, /השאר פנוי להזמנה/);
  assert.match(source, /נעילת השעה/);
});

test('Smart Fill owner cards do not expose redundant ranking scores or English generic actions', () => {
  assert.doesNotMatch(source, /ציון התאמה/);
  assert.doesNotMatch(source, /no-show/);
  assert.doesNotMatch(source, /הכנת WhatsApp/);
  assert.doesNotMatch(source, /מילוי ידני לפי דירוג/);
  assert.doesNotMatch(source, /יצירת קישור הצעה/);
});
