const { formatMoney } = require('./format');

function summary(invoice) {
  return `Invoice ${invoice.number}: ${formatMoney(invoice.totalCents)}`;
}

module.exports = { summary };
