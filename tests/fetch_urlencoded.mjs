const req = new Request('https://example.org/', {
  method: 'POST',
  headers: {'Content-Type':'application/x-www-form-urlencoded; charset=UTF-8'},
  body: 'key=a+b&key=%2B&empty=&code=%E4%BD%A0'
})
req.formData().then(form => {
  if (!req.bodyUsed || form.getAll('key').join('|') !== 'a b|+' ||
      form.get('empty') !== '' || form.get('code') !== '你') throw Error('invalid form')
  console.log('PASS urlencoded')
})
