import { redirect } from 'next/navigation';

export default async function SalesIndustryRedirect({ params, searchParams }) {
  const resolvedParams = await params;
  const resolvedSearchParams = await searchParams;
  const requestedIndustry = resolvedParams.industry === 'fitness' ? 'fit' : resolvedParams.industry;
  const industry = ['barber', 'beauty', 'fit', 'wellness'].includes(requestedIndustry) ? requestedIndustry : 'barber';
  const name = typeof resolvedSearchParams?.name === 'string' ? resolvedSearchParams.name.slice(0, 120) : '';
  const view = ['customer', 'owner'].includes(resolvedSearchParams?.view) ? resolvedSearchParams.view : 'customer';
  const query = new URLSearchParams({ industry, sales: '1', view });
  if (name) query.set('name', name);
  redirect(`/demo?${query.toString()}`);
}
