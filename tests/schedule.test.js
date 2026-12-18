const test = require('node:test');
const assert = require('node:assert/strict');
const schedule = require('../dist/schedule.js');

test('o expediente padrão corresponde à ficha do Studio Bruno Dantas', () => {
  const week = [[], [], [[600, 1080]], [[600, 1140]], [[480, 1200]], [[480, 1200]], [[480, 1080]]];
  for (let day = 0; day <= 6; day++) {
    assert.deepEqual(schedule.weekly(day, {}), week[day]);
  }
});

test('feriados de São Paulo fecham mesmo com semana inteira aberta', () => {
  const dates = ['01-01', '01-25', '04-03', '04-21', '05-01', '06-04', '07-09',
    '09-07', '10-12', '11-02', '11-15', '11-20', '12-25'].map((day) => '2026-' + day);
  assert.deepEqual([...schedule.holidays(2026).keys()].sort(), dates);
  for (const date of dates) {
    assert.deepEqual(schedule.forDate(date, { 0: [[480, 900]], 1: [[480, 900]] }), []);
  }
  assert.equal(schedule.holiday('2027-03-26'), 'Sexta-feira Santa');
  assert.equal(schedule.holiday('2027-05-27'), 'Corpus Christi');
  assert.equal(schedule.holiday('2026-02-17'), undefined);
});

test('serviço precisa caber inteiro entre pausas', () => {
  const periods = schedule.forDate('2026-12-22', { breaks: [[750, 810], [900, 915]] });
  assert.deepEqual(periods, [[600, 750], [810, 900], [915, 1080]]);
  assert.equal(schedule.fits(periods, 690, 60), true);
  assert.equal(schedule.fits(periods, 705, 60), false);
  assert.equal(schedule.fits(periods, 705, 180), false);
  assert.equal(schedule.fits(periods, 810, 90), true);
  assert.equal(schedule.fits(periods, 900, 15), false);
  assert.equal(schedule.fits(periods, 1020, 60), true);
  assert.equal(schedule.fits(periods, 1020, 61), false);
});

test('a exceção da data substitui feriado, horário semanal e pausas só naquele dia', () => {
  const rules = { 5: [[600, 900]], breaks: [[750, 810]], '2026-12-25': [[480, 780]], '2026-12-26': [] };
  assert.deepEqual(schedule.forDate('2026-12-25', rules), [[480, 780]]);
  assert.deepEqual(schedule.forDate('2026-12-18', rules), [[600, 750], [810, 900]]);
  assert.deepEqual(schedule.forDate('2026-12-26', rules), []);
  assert.deepEqual(schedule.forDate('2027-12-25', rules), []);
  delete rules['2026-12-25'];
  assert.deepEqual(schedule.forDate('2026-12-25', rules), []);
});

test('domingo especial aceita intervalos contíguos e bloqueios parciais', () => {
  const rules = { '2026-12-20': [[480, 600], [600, 780]] };
  const sunday = schedule.forDate('2026-12-20', rules);
  assert.equal(schedule.fits(sunday, 540, 120), true);
  assert.deepEqual(schedule.subtract(sunday, [[465, 495], [630, 645], [765, 810]]),
    [[495, 630], [645, 765]]);
  assert.deepEqual(schedule.forDate('2026-12-27', rules), []);
  assert.deepEqual(rules['2026-12-20'], [[480, 600], [600, 780]]);
});
