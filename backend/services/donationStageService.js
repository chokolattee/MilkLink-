// The one place that changes a donation's stages:
//   setStage      donationStage (donor-facing progress), written to stageHistory
//   setMilkStage  milkStage (inventory Stage A-D), written to movements
// Both run in the caller's transaction. A donation already in the target stage
// is left untouched.
const { Donation } = require('../models');
const { statuses } = require('../config/contracts');
const rules = require('../utils/workflowRules');
const ApiError = require('../utils/ApiError');

/**
 * Moves the given donations to `to`. `only` limits the move to donations whose
 * current stage is in that list (e.g. only donations still waiting on the
 * donor), so a later stage is never pulled back. Returns the moved donations.
 */
async function setStage(donationIds, to, by, note, session, only = null) {
  if (!statuses.donationStages.includes(to)) throw new Error(`Unknown donation stage ${to}`);
  if (!donationIds || !donationIds.length) return [];
  const filter = { _id: { $in: donationIds }, donationStage: { $ne: to } };
  if (only) filter.donationStage = { $in: only.filter((s) => s !== to) };
  const docs = await Donation.find(filter).session(session || null);
  for (const d of docs) {
    d.stageHistory.push({ from: d.donationStage, to, by, note });
    d.donationStage = to;
    await d.save({ session });
  }
  return docs;
}

/**
 * Moves in-stock donations to inventory stage `to` (A-D). Each move must be an
 * allowed one (rules.STAGE_MOVES): a stage is never skipped. `extra` sets other
 * inventory fields in the same save (e.g. storage place after pasteurization).
 * Records previous stage, new stage, personnel, time and remarks.
 */
async function setMilkStage(donationIds, to, by, remarks, session, { activity = 'StageChanged', batch = null, extra = {}, location } = {}) {
  if (!statuses.milkStages.includes(to)) throw new Error(`Unknown milk stage ${to}`);
  if (!donationIds || !donationIds.length) return [];
  const docs = await Donation.find({ _id: { $in: donationIds }, inventoryState: 'InStock', milkStage: { $ne: to } }).session(session || null);
  for (const d of docs) {
    const err = rules.stageMoveError(d.milkStage, to);
    if (err) throw ApiError.conflict(`${d.donationCode}: ${err}`);
    d.movements.push({ activity, by, fromStage: d.milkStage, toStage: to, quantityMl: d.totalVolumeMl, batch, location, remarks });
    d.milkStage = to;
    Object.assign(d, extra);
    await d.save({ session });
  }
  return docs;
}

/** Takes in-stock donations out of the stages (Discarded or Depleted), with a movement entry. */
async function closeInventory(donationIds, state, by, remarks, session, batch = null) {
  if (!['Discarded', 'Depleted'].includes(state)) throw new Error(`Unknown closing state ${state}`);
  if (!donationIds || !donationIds.length) return [];
  const docs = await Donation.find({ _id: { $in: donationIds }, inventoryState: 'InStock' }).session(session || null);
  for (const d of docs) {
    d.movements.push({ activity: state, by, fromStage: d.milkStage, toStage: null, quantityMl: d.totalVolumeMl, batch, remarks });
    d.inventoryState = state;
    await d.save({ session });
  }
  return docs;
}

module.exports = { setStage, setMilkStage, closeInventory };
