const { z, trimmed, phone } = require('./common');

// A donor's pickup address (address book entry).
const address = z.object({
  label: z.string().trim().max(40).optional().default(''),
  contactPerson: trimmed(150),
  contactNumber: phone,
  houseNumber: z.string().trim().max(100).optional().default(''),
  street: trimmed(200),
  barangay: trimmed(100),
  city: trimmed(100),
  landmark: z.string().trim().max(200).optional().default(''),
  makeDefault: z.boolean().optional().default(false),
});

// 'profile' (the registered address) or a saved address id.
const addressId = z.object({ addressId: z.string().regex(/^(profile|[0-9a-f]{24})$/, 'Invalid address id') });

module.exports = { address, addressId };
