## Email Initiative

[x] Add welcome email
    - [x] Before action
[ ] Refine trip email
[ ] Verify other emails


## Inventory Emails
### Used
 - Welcome Email Mailer
    - [ ] Confirmed to be good?
 - Trip Summary Mailer
    - [ ] Confirmed to be good?
 - Reset Password Instructions
    - [ ] Confirmed to be good?

 ### Unused
 - Confirmation Instructions
    - [ ] Confirmed to be good?
 - Email Changed
    - [ ] Confirmed to be good?
 - Password Change
    - [ ] Confirmed to be good?
 - Unlock
    - [ ] Confirmed to be good?

## Deploy to GoDady Initiative

- Copy data from spot2fish to new spot2fish
 - heroku pg:copy spot2fish::HEROKU_POSTGRESQL_CRIMSON_URL DATABASE_URL --app integration-spot2fish
- update dns
- verify records
- delete old spot2fish
