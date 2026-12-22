import test from 'node:test';
import assert from 'node:assert/strict';
import { MetaWhatsAppCloudAdapter, classifyMetaError, validateTemplateDelivery } from './metaWhatsAppProvider.mjs';

test('Meta adapter fails closed unless real delivery and connection details are complete', () => {
  assert.equal(validateTemplateDelivery({realDeliveryEnabled:false}).code,'REAL_DELIVERY_DISABLED');
  assert.equal(validateTemplateDelivery({realDeliveryEnabled:true,graphApiVersion:'',phoneNumberId:'12345',accessToken:'token',recipientPhone:'+972501234567',templateName:'mybooking_test',languageCode:'he'}).code,'INVALID_GRAPH_VERSION');
  assert.equal(validateTemplateDelivery({realDeliveryEnabled:true,graphApiVersion:'v27.0',phoneNumberId:'123456789',accessToken:'token',recipientPhone:'+972501234567',templateName:'mybooking_test',languageCode:'he'}).ok,true);
});

test('Meta adapter validates message ID and classifies retryable server responses', async () => {
  const adapter=new MetaWhatsAppCloudAdapter({realDeliveryEnabled:true,graphApiVersion:'v27.0',fetchImpl:async()=>{return {ok:false,status:429,json:async()=>({error:{code:429,message:'rate limited'}})}}});
  const result=await adapter.sendTemplate({phoneNumberId:'123456789',accessToken:'token',recipientPhone:'+972501234567',templateName:'mybooking_test',languageCode:'he'});
  assert.equal(result.retryable,true);
  assert.equal(result.errorCode,'META_RATE_LIMIT');
  assert.equal(classifyMetaError(190,{error:{code:190}}).retryable,false);
});

test('Meta adapter returns provider message ID only for accepted submission', async () => {
  const adapter=new MetaWhatsAppCloudAdapter({realDeliveryEnabled:true,graphApiVersion:'v27.0',fetchImpl:async()=>{return {ok:true,status:200,json:async()=>({messages:[{id:'wamid.test'}],messaging_product:'whatsapp'})}}});
  const result=await adapter.sendTemplate({phoneNumberId:'123456789',accessToken:'token',recipientPhone:'+972501234567',templateName:'mybooking_test',languageCode:'he'});
  assert.equal(result.ok,true);
  assert.equal(result.providerMessageId,'wamid.test');
  assert.equal(result.state,'submitted');
});
