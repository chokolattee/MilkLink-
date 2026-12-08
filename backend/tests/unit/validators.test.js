const v = require('../../validators/applicationValidators');

const consent = { informationAccuracy: true, dataPrivacy: true, acknowledgment: true, termsAccepted: true, printedName: 'Maria Santos Cruz' };

const donor = () => ({
  personal: { firstName: 'Maria', lastName: 'Cruz', dateOfBirth: '1995-04-02', contactNumber: '0917 123 4567' },
  address: { outsidePasig: false, street: '12 Rizal St', barangay: 'Kapitolyo' },
  children: [{ name: 'Baby Cruz', dateOfBirth: '2026-09-01', sex: 'Female', birthWeightKg: '3.1', gestationWeeks: 39 }],
  donorType: 'Community',
  answers: { interview: {}, medicalHistory: {}, childHealth: {} },
  consent,
});

describe('donor application schema', () => {
  test('email is optional and city defaults to Pasig', () => {
    const r = v.donorApplication.safeParse(donor());
    expect(r.success).toBe(true);
    expect(r.data.personal.email).toBeNull();
    expect(r.data.address.city).toBe('Pasig City');
    expect(r.data.personal.contactNumber).toBe('09171234567');
  });

  test('invalid email is rejected only when given', () => {
    const d = donor();
    d.personal.email = 'not-an-email';
    expect(v.donorApplication.safeParse(d).success).toBe(false);
  });

  test('outside Pasig requires a city', () => {
    const d = donor();
    d.address.outsidePasig = true;
    expect(v.donorApplication.safeParse(d).success).toBe(false);
  });

  test('Pasig district is derived from barangay when omitted', () => {
    const r = v.donorApplication.safeParse(donor());
    expect(r.data.address.district).toBe('District 1');
  });

  test('Pasig barangay must belong to the chosen district', () => {
    const d = donor();
    d.address.district = 'District 2';
    expect(v.donorApplication.safeParse(d).success).toBe(false);
    d.address.district = 'District 1';
    d.address.houseNumber = 'Unit 4B';
    const r = v.donorApplication.safeParse(d);
    expect(r.success).toBe(true);
    expect(r.data.address.houseNumber).toBe('Unit 4B');
  });

  test('unknown Pasig barangay is rejected', () => {
    const d = donor();
    d.address.barangay = 'Wack-Wack';
    expect(v.donorApplication.safeParse(d).success).toBe(false);
  });

  test('consent must be accepted and printed name complete', () => {
    const d = donor();
    d.consent = { ...consent, termsAccepted: false };
    expect(v.donorApplication.safeParse(d).success).toBe(false);
    d.consent = { ...consent, printedName: 'Maria' };
    expect(v.donorApplication.safeParse(d).success).toBe(false);
  });
});

describe('recipient application schema', () => {
  const recipient = () => ({
    guardian: {
      firstName: 'Jose',
      middleName: 'Reyes',
      lastName: 'Garcia',
      relationship: 'Father',
      contactNumber: '+639171234567',
      residesInPasig: false,
      street: '5 Shaw Blvd',
    },
    child: { name: 'Baby Garcia', dateOfBirth: '2026-11-20', sex: 'Male', birthWeightKg: 1.8, gestationWeeks: 33 },
    answers: { feedingMedical: {}, request: {} },
    consent,
  });

  test('non-Pasig residents must give barangay and city', () => {
    expect(v.recipientApplication.safeParse(recipient()).success).toBe(false);
    const r = recipient();
    r.guardian.barangay = 'Wack-Wack';
    r.guardian.city = 'Mandaluyong';
    expect(v.recipientApplication.safeParse(r).success).toBe(true);
  });

  test('Pasig residents must pick a Pasig barangay and get city Pasig', () => {
    const r = recipient();
    r.guardian.residesInPasig = true;
    expect(v.recipientApplication.safeParse(r).success).toBe(false);
    r.guardian.district = 'District 2';
    r.guardian.barangay = 'Santolan';
    const res = v.recipientApplication.safeParse(r);
    expect(res.success).toBe(true);
    expect(res.data.guardian.city).toBe('Pasig City');
  });

  test('numeric fields are validated', () => {
    const r = recipient();
    r.guardian.residesInPasig = true;
    r.child.birthWeightKg = 'heavy';
    expect(v.recipientApplication.safeParse(r).success).toBe(false);
  });

  test('future birth dates are rejected', () => {
    const r = recipient();
    r.guardian.residesInPasig = true;
    r.child.dateOfBirth = '2999-01-01';
    expect(v.recipientApplication.safeParse(r).success).toBe(false);
  });
});
