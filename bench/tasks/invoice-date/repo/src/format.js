function formatDate(d) {
  return d.toISOString().slice(0, 10);
}

function formatMoney(cents) {
  return `€${(cents / 100).toFixed(2)}`;
}

module.exports = { formatDate, formatMoney };
