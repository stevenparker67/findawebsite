"""Read-only smoke test of the published directory on a phone-sized browser."""
import re
from playwright.sync_api import sync_playwright, expect

BASE = 'https://findukbusiness.co.uk'
with sync_playwright() as pl:
    browser = pl.chromium.launch(channel='chrome')
    context = browser.new_context(viewport={'width':390,'height':844},
        geolocation={'latitude':51.4545,'longitude':-2.5879},
        permissions=['geolocation'], service_workers='block')
    # All writes, including optional statistics and any form submission, are blocked.
    def read_only(route):
        request = route.request
        if request.method not in ('GET', 'HEAD', 'OPTIONS'):
            return route.fulfill(status=204, body='')
        # Map controls and directory data are tested without downloading base-map images.
        if 'tile.openstreetmap.org' in request.url:
            return route.abort()
        return route.continue_()
    context.route('**/*', read_only)
    page = context.new_page()
    page.set_default_timeout(20000)
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.goto(BASE+'/', wait_until='domcontentloaded')
    page.locator('#keyword').fill('Structural Engineers')
    page.locator('#location').fill('Bristol')
    page.locator('#search-directory').click()
    expect(page.locator('#results')).to_contain_text('Xponexus Engineering Ltd')
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth+1')
    print('PASS: live Bristol directory search and phone-sized layout')
    page.locator('#use-location').click()
    expect(page.locator('#nearby-radius')).to_be_enabled()
    page.locator('#map-town').fill('Bristol')
    page.locator('#centre-map-town').click()
    expect(page.locator('#amenity-status')).to_contain_text('approximate town centre for Bristol')
    page.locator('#amenity-type').select_option('pharmacy')
    page.locator('#amenity-radius').select_option('5')
    page.locator('#load-amenities').click()
    expect(page.locator('#nearest-list li').first).to_be_visible()
    assert page.locator('#nearest-list li').count() <= 10
    print('PASS: live Bristol map data, pharmacy filter, radius and nearest results')
    page.locator('#map-town').fill('SW1A 1AA')
    page.locator('#centre-map-town').click()
    expect(page.locator('#amenity-status')).to_contain_text('postcode centre SW1A 1AA')
    print('PASS: live public postcode lookup')
    page.get_by_role('link', name='Register your business', exact=True).first.click()
    expect(page).to_have_url(re.compile(re.escape(BASE)+r'/register(?:\.html)?/?
    expect(page.get_by_role('heading', name='Founding Business application')).to_be_visible()
    expect(page.locator('button[type=submit]')).to_be_visible()
    page.get_by_role('link', name='Back to home', exact=False).click()
    expect(page.locator('#keyword')).to_be_visible()
    assert not errors, errors
    print('PASS: registration and back-home navigation, no JavaScript errors, no submissions')
    browser.close()
))
    expect(page.get_by_role('heading', name='Founding Business application')).to_be_visible()
    expect(page.locator('button[type=submit]')).to_be_visible()
    page.get_by_role('link', name='Back to home', exact=False).click()
    expect(page.locator('#keyword')).to_be_visible()
    assert not errors, errors
    print('PASS: registration and back-home navigation, no JavaScript errors, no submissions')
    browser.close()
