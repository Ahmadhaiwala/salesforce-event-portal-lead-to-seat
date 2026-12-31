// The sign-up and booking forms: dropdown choices and what counts as filled in correctly.

// Letters, digits and . _ % + - before the @; a real domain with a 2+ letter ending after it. Rejects stray
// characters such as a trailing backslash, which Salesforce would refuse at insert.
export const EMAIL_PATTERN = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$/;
export const EMPTY_FORM = {
    firstName: '',
    lastName: '',
    email: '',
    phone: '',
    jobTitle: '',
    qualification: '',
    accountType: '', // 'Individual' or 'Company'
    company: '',
    yearsOfExperience: null
};

// '' when the address is fine, otherwise the message to show under the field
export function emailError(value) {
    const e = (value || '').trim();
    if (!e) return 'Enter your email.';
    return EMAIL_PATTERN.test(e) ? '' : 'Enter a valid email address.';
}

// Every detail the first two steps ask for is present and valid.
export function isProfileComplete(form) {
    const f = form;
    const y = f.yearsOfExperience;
    return !!(
        f.firstName &&
        f.firstName.trim() &&
        f.lastName &&
        f.lastName.trim() &&
        f.email &&
        EMAIL_PATTERN.test(f.email.trim()) &&
        f.jobTitle &&
        f.qualification &&
        (f.accountType === 'Individual' || (f.accountType === 'Company' && f.company && f.company.trim())) &&
        y !== null &&
        y !== undefined &&
        !Number.isNaN(y) &&
        y >= 0 &&
        y <= 60
    );
}

// The choices shown in the Qualification dropdown. Add or remove a line to change the list.
export function qualificationOptions(wizard) {
    return [
        '10th / High School',
        '12th / Higher Secondary',
        'Diploma',
        'B.Tech / B.E.',
        'BCA',
        'B.Sc',
        'B.Com',
        'BBA',
        'B.A.',
        'M.Tech / M.E.',
        'MCA',
        'M.Sc',
        'MBA',
        'PhD',
        'Other'
    ].map((t) => ({ label: t, value: t, selected: t === wizard.form.qualification }));
}

// The choices shown in the Job Title dropdown. Add or remove a line to change the list.
export function jobTitleOptions(wizard) {
    return [
        'Software Developer',
        'Salesforce Developer',
        'Salesforce Admin',
        'Business Analyst',
        'Data Analyst / Scientist',
        'QA / Test Engineer',
        'Project / Product Manager',
        'Team Lead / Manager',
        'Consultant',
        'Freelancer',
        'Other'
    ].map((t) => ({ label: t, value: t, selected: t === wizard.form.jobTitle }));
}

export function stepErrors(wizard) {
    const f = wizard.form;
    const errors = {};
    if (wizard.step === 1) {
        if (!wizard.authOk && !wizard.petNameValid(wizard.petName))
            errors.petName = 'Enter your pet\u2019s name (at least 2 letters or numbers).';
        if (!f.firstName || !f.firstName.trim()) errors.firstName = 'Enter your first name.';
        if (!f.lastName || !f.lastName.trim()) errors.lastName = 'Enter your last name.';
        if (!f.email || !f.email.trim()) {
            errors.email = 'Enter your email.';
        } else if (!EMAIL_PATTERN.test(f.email.trim())) {
            errors.email = 'Enter a valid email address.';
        }
    } else if (wizard.step === 2) {
        if (!f.jobTitle) errors.jobTitle = 'Select your job title.';
        if (!f.qualification) errors.qualification = 'Select your qualification.';
        if (f.accountType !== 'Individual' && f.accountType !== 'Company') {
            errors.accountType = 'Choose Individual or Company.';
        } else if (f.accountType === 'Company' && (!f.company || !f.company.trim())) {
            errors.company = 'Enter your company.';
        }
        const y = f.yearsOfExperience;
        if (y === null || y === undefined || Number.isNaN(y)) {
            errors.yearsOfExperience = 'Enter your years of experience.';
        } else if (y < 0 || y > 60) {
            errors.yearsOfExperience = 'Enter a number from 0 to 60.';
        }
    }
    return errors;
}

// the same rules as the two form steps, checked together
export function profileErrors(wizard) {
    const f = wizard.form;
    const errors = {};
    if (!f.firstName || !f.firstName.trim()) errors.firstName = 'Enter your first name.';
    if (!f.lastName || !f.lastName.trim()) errors.lastName = 'Enter your last name.';
    if (!f.email || !f.email.trim()) {
        errors.email = 'Enter your email.';
    } else if (!EMAIL_PATTERN.test(f.email.trim())) {
        errors.email = 'Enter a valid email address.';
    }
    if (!f.jobTitle) errors.jobTitle = 'Select your job title.';
    if (!f.qualification) errors.qualification = 'Select your qualification.';
    if (f.accountType !== 'Individual' && f.accountType !== 'Company') {
        errors.accountType = 'Choose Individual or Company.';
    } else if (f.accountType === 'Company' && (!f.company || !f.company.trim())) {
        errors.company = 'Enter your company.';
    }
    const y = f.yearsOfExperience;
    if (y === null || y === undefined || Number.isNaN(y)) {
        errors.yearsOfExperience = 'Enter your years of experience.';
    } else if (y < 0 || y > 60) {
        errors.yearsOfExperience = 'Enter a number from 0 to 60.';
    }
    return errors;
}
