-include ../Makefile.testdir

NBFT_HOST = nqn=nqn.2014-08.org.nvmexpress:uuid:3f1d5c2e-8a4b-4e6f-9c1d-2b7a0e5f4d31,id=3f1d5c2e-8a4b-4e6f-9c1d-2b7a0e5f4d31
NBFT_SUBSYSTEM = ip=192.168.50.1,port=4420,nqn=nqn.2009-06.dracut:root,nsid=1

nbft-static.table: Makefile nbft.py
	python3 nbft.py \
		--host $(NBFT_HOST) \
		--hfi ip=192.168.50.101,prefix=24,gw=192.168.50.1,dns1=192.168.50.1,mac=52:54:00:12:34:00,pci=00:03.0,hostname=nvmf-nbft \
		--subsystem $(NBFT_SUBSYSTEM) >$@

nbft-dhcp.table: Makefile nbft.py
	python3 nbft.py \
		--host $(NBFT_HOST) \
		--hfi ip=192.168.50.100,prefix=24,dhcp=192.168.50.1,mac=52:54:00:12:34:00,pci=00:03.0 \
		--subsystem $(NBFT_SUBSYSTEM) >$@
